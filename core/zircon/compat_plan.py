"""Plan and apply the import edits that make one Mach-O load on a target OS.

For every strong import that the target OS does not provide:
  1. if the symbol exists on the target OS in another library (Swift overlay
     relocations, given as JSON [[library, symbol, target_library], ...]),
     the import is retargeted there;
     or, failing that, exactly one target-OS library exports it (a Swift overlay
     that later moved into its framework, such as libswiftUIKit -> UIKit in 16.4);
  2. otherwise, if one of the given ZIRCON frameworks exports it, the import is
     retargeted to that framework's install name;
  3. otherwise the plan fails (nothing is written).
Symbols named in --replace (present on the target OS but broken there) are
retargeted to the ZIRCON framework that exports them even though the OS
provides them.
Libraries that do not exist on the target OS at all are then weak-linked:
their remaining imports are made weak and the load command becomes
LC_LOAD_WEAK_DYLIB. Every step goes through import_retarget (reversible,
manifested), and the result is verified with verify_imports.

Usage:
  python -m core.zircon.compat_plan <in> <out> <manifest-dir> --tbd D --absent F --reexports F
         [--relocations F.json --image KEY] --framework <built ZIRCON Mach-O> ...
"""
from __future__ import annotations

import argparse
import json
import sys
from collections import defaultdict
from pathlib import Path

from core.zircon import import_retarget as rt
from core.zircon.imports import image_imports
from core.zircon.missing_symbols import parse_tbds, resolver
from core.zircon.verify_imports import exports_of, verify


class PlanError(Exception):
    pass


def plan(binary: Path, tbd: Path, absent: set[str], reexports: Path, relocations: list, frameworks: list[Path],
         replace: frozenset[str] = frozenset()):
    exports, rx = parse_tbds(tbd)
    for line in reexports.read_text().splitlines():
        a, b = line.split("\t"); rx[a].add(b)
    visible = resolver(exports, rx)
    ours = dict(exports_of(p) for p in frameworks)
    reloc = {(lib, sym): tgt for lib, sym, tgt in relocations}
    os_owner = defaultdict(set)                     # symbol -> target-OS libraries exporting it directly
    for inst, names in exports.items():
        if inst not in absent:
            for n in names:
                os_owner[n].add(inst)
    dylibs, imports = image_imports(binary)
    by_short = {}
    for d in dylibs:
        base = d.rsplit("/", 1)[-1]
        by_short[base.removesuffix(".dylib")] = d; by_short[base] = d; by_short.setdefault(base.split(".")[0], d)
    groups, unresolved = defaultdict(list), []
    weak_left = defaultdict(list)       # absent library -> imports still bound to it
    for lib, sym, kind in imports:
        path = by_short.get(lib, lib)
        if not path.startswith(("/System/", "/usr/lib/")):
            continue
        if path not in absent and sym in visible(path):
            owner = [inst for inst, names in ours.items() if sym in names] if sym in replace else []
            if owner:
                groups[(path, owner[0])].append(sym)
            continue
        if kind == "weak":
            if path in absent:
                weak_left[path].append(sym)
            continue
        if (path, sym) in reloc:
            groups[(path, reloc[(path, sym)])].append(sym)
            continue
        moved = os_owner.get(sym, set()) - {path}
        if len(moved) == 1:
            groups[(path, next(iter(moved)))].append(sym)
            continue
        owner = [inst for inst, names in ours.items() if sym in names]
        if owner:
            groups[(path, owner[0])].append(sym)
        else:
            unresolved.append((path, sym))
    linked_absent = sorted(p for p in strong_dylibs(binary) if p in absent)
    return groups, unresolved, linked_absent, weak_left


def strong_dylibs(binary: Path) -> list[str]:
    """Install names of LC_LOAD_DYLIB (not weak / re-export / upward) commands."""
    data = binary.read_bytes()
    out = []
    for off, cmd, size in rt._cmds(data):
        if cmd == rt.LC_LOAD_DYLIB:
            name_off = int.from_bytes(data[off + 8:off + 12], "little")
            out.append(data[off + name_off:off + size].split(b"\0", 1)[0].decode())
    return out


def apply(src: Path, dst: Path, mdir: Path, groups, linked_absent, weak_left) -> list[dict]:
    mdir.mkdir(parents=True, exist_ok=True)
    steps, cur, n = [], src, 0
    tmp = dst.with_suffix(".step")
    for (lib, tgt), syms in sorted(groups.items()):
        n += 1; nxt = Path(f"{tmp}{n}")
        r = rt.edit(cur, nxt, sorted(set(syms)), lib, "retarget", tgt)
        (mdir / f"{n:02d}-retarget-{lib.rsplit('/', 1)[-1]}-to-{tgt.rsplit('/', 1)[-1]}.json").write_text(json.dumps(r, indent=1))
        steps.append({"step": n, "retarget": len(set(syms)), "from": lib, "to": tgt})
        if cur != src: cur.unlink()
        cur = nxt
    for lib in linked_absent:
        if weak_left.get(lib):
            n += 1; nxt = Path(f"{tmp}{n}")
            r = rt.edit(cur, nxt, sorted(set(weak_left[lib])), lib, "weak")
            (mdir / f"{n:02d}-weak-imports-{lib.rsplit('/', 1)[-1]}.json").write_text(json.dumps(r, indent=1))
            steps.append({"step": n, "weak": len(set(weak_left[lib])), "lib": lib})
            if cur != src: cur.unlink()
            cur = nxt
        n += 1; nxt = Path(f"{tmp}{n}")
        r = rt.weaken_library(cur, nxt, lib)
        (mdir / f"{n:02d}-weaken-library-{lib.rsplit('/', 1)[-1]}.json").write_text(json.dumps(r, indent=1))
        steps.append({"step": n, "weaken_library": lib})
        if cur != src: cur.unlink()
        cur = nxt
    if cur == src:
        dst.write_bytes(src.read_bytes())
    else:
        cur.rename(dst)
    return steps


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst"); ap.add_argument("manifest_dir")
    ap.add_argument("--tbd", required=True); ap.add_argument("--absent", required=True); ap.add_argument("--reexports", required=True)
    ap.add_argument("--relocations"); ap.add_argument("--image")
    ap.add_argument("--framework", action="append", default=[])
    ap.add_argument("--replace", action="append", default=[], help="file of broken OS symbols to route to ZIRCON")
    a = ap.parse_args(argv)
    absent = set(Path(a.absent).read_text().split())
    relocs = json.loads(Path(a.relocations).read_text()).get(a.image, []) if a.relocations else []
    fws = [Path(f) for f in a.framework]
    replace = frozenset(s for f in a.replace for s in Path(f).read_text().split() if not s.startswith("#") and s.startswith("_"))
    groups, unresolved, linked_absent, weak_left = plan(Path(a.src), Path(a.tbd), absent, Path(a.reexports), relocs, fws, replace)
    if unresolved:
        for lib, sym in unresolved:
            print(f"NO PROVIDER\t{lib}\t{sym}")
        print(f"{len(unresolved)} strong imports have no provider; nothing written")
        return 1
    steps = apply(Path(a.src), Path(a.dst), Path(a.manifest_dir), groups, linked_absent, weak_left)
    for s in steps:
        print(s)
    r = verify(Path(a.dst), Path(a.tbd), absent, Path(a.reexports), fws)
    n = sum(len(v) for v in r["unresolved_strong"].values())
    print(f"verify: checked {r['checked']}, unresolved strong {n}, weak binding NULL {r['unresolved_weak']}")
    return 1 if n else 0


if __name__ == "__main__":
    sys.exit(main())
