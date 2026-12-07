"""Rewrite Objective-C-protocol symbolic references in Swift mangled names
into the textual form older Swift runtimes understand.

Swift compilers targeting newer OS releases may encode an @objc protocol in a
mangled type name as the symbolic reference byte 0x0c followed by a 32-bit
relative offset to a record, whose own 32-bit relative offset points at an
`__objc_protorefs` slot (the Protocol*). The Swift runtime of iOS 16 has no
case for 0x0c: resolving such a name returns NULL. Older compilers wrote the
protocol textually, which every runtime resolves:
    Objective-C protocol  Foo                 ->  So3FooP
    Swift @objc protocol  _TtP3Mod5Proto_     ->  3Mod5ProtoP

The rewritten names are longer, so each affected name is written anew into the
zero padding at the end of the __TEXT segment, or a new __ZRNAMES segment (its
other symbolic references re-based), and every reference to the old name is
redirected. The work is done by the universal engine (library/engine), so the
Mac pipeline and the on-device patcher share one implementation: references are
found by record layout (Swift metadata records, {name, length} demangling caches,
key path patterns walked component by component with their +1-tagged type
references, and chained-fixup rebases).
Refuses (raises) when the padding is too small, a name is not referenced, a
protocol record cannot be decoded, or a name contains a substitution reference
after the rewritten protocol (indices could shift).

Usage: python -m core.zircon.objc_symref_downgrade <in> <out> [--manifest m.json]
The output must be re-signed.
"""
from __future__ import annotations

import hashlib
import json
import struct
import sys
from pathlib import Path


class DowngradeError(Exception):
    pass


def remaining(path: Path) -> list[str]:
    """Referenced names in `path` that still hold an Objective-C protocol symbolic reference."""
    E = _engine()
    m = E.MachO(Path(path), write=False)
    try:
        plan = E.plan_names(m)
        return [hex(s0) for s0 in plan["names"]] if plan else []
    finally:
        m.close()


def _engine():
    import importlib.util
    spec = importlib.util.spec_from_file_location(
        "zircon_engine", Path(__file__).resolve().parents[2] / "library" / "engine" / "zircon_engine.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules.setdefault("zircon_engine", mod)
    spec.loader.exec_module(mod)
    return sys.modules["zircon_engine"]


def downgrade(src: Path, dst: Path) -> dict:
    E = _engine()
    src, dst = Path(src), Path(dst)
    dst.write_bytes(src.read_bytes())
    try:
        m = E.MachO(dst)
        plan = E.plan_names(m)
        if not plan or not plan["names"]:
            m.close()
            return {"rewritten": 0, "unreferenced": [hex(p) for p in (plan or {}).get("unreferenced", [])]}
        lo, hi = E.text_padding(m)
        segment_added = None
        if plan["need"] > hi - lo:
            m.close()
            size = (plan["need"] + E.PAGE - 1) & ~(E.PAGE - 1)
            grown = dst.with_suffix(".zrnames")
            at = E.insert_segment(dst, grown, "__ZRNAMES", size)
            grown.replace(dst)
            m = E.MachO(dst)
            plan = E.plan_names(m)
            lo, hi = at, at + size
            segment_added = {"segment": "__ZRNAMES", "vmaddr": hex(at), "size": size}
        changed = E.write_names(m, plan, lo, hi)
        m.m.flush()
        m.close()
        E.only_these_changed(src, dst, changed, grown=bool(segment_added))
    except E.EngineError as e:
        raise DowngradeError(str(e)) from e
    left = remaining(dst)
    if left:
        raise DowngradeError(f"{len(left)} referenced names still hold an Objective-C protocol reference: {left[:5]}")
    names = plan["names"]
    return {"rewritten": len(names), "unreferenced": [hex(p) for p in plan["unreferenced"]],
            "segment_added": segment_added, "bytes_used": changed[0][1], "free_bytes": hi - lo,
            "references": sum(len(n["sources"]) for n in names.values()),
            "names": [{"old": hex(o), "new": hex(n["placed"]), "old_len": n["length"], "new_len": n["new_len"],
                       "sources": [[hex(w), k] for w, k in n["sources"]]} for o, n in sorted(names.items())],
            "input_sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
            "output_sha256": hashlib.sha256(dst.read_bytes()).hexdigest()}


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst"); ap.add_argument("--manifest")
    a = ap.parse_args()
    r = downgrade(Path(a.src), Path(a.dst))
    if a.manifest:
        Path(a.manifest).write_text(json.dumps(r, indent=1))
    print({k: v for k, v in r.items() if k not in ("edits", "names")})
