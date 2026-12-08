"""Mark the Swift 6 `Failure` witnesses of AsyncSequence / AsyncIteratorProtocol conformances for
iOS releases before 18 (library/engine/zircon_engine.py, "1b"; the runtime part is
ZirconSwiftRuntimeCompat's Sources/assoc_failure.c).

Each Failure witness is pointed at a "ZRFAILW1" record written into the zero padding at the end of
__TEXT; the record keeps the original mangled name and says how to evaluate it. Nothing else changes,
which is checked byte for byte. The app's imports of swift_getAssociatedTypeWitness and
swift_getAssociatedConformanceWitness must also be routed to ZirconSwiftRuntimeCompat (pass
library/db/failure_routed.txt to compat_plan --replace).

Usage: python -m core.zircon.failure_witness <in> <out> [--manifest m.json]
The output must be re-signed. Refuses (exits 1) when the padding is too small, and (exits 3) when a
Failure witness has a form the runtime part cannot evaluate, which would be a fatal error at run time.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

from core.zircon.objc_symref_downgrade import _engine


def mark(src: Path, dst: Path) -> dict:
    E = _engine()
    src, dst = Path(src), Path(dst)
    dst.write_bytes(src.read_bytes())
    m = E.MachO(dst)
    try:
        imports = E.imports_failure(m)
        plan = E.plan_failure_witnesses(m)
        lo, hi = E.text_padding(m)
        changed = E.write_failure_witnesses(m, plan, lo, hi)
        m.m.flush()
    finally:
        m.close()
    E.only_these_changed(src, dst, changed)
    return {
        # Imports AsyncSequence/AsyncIteratorProtocol.Failure: route its associated type and conformance
        # lookups to ZirconSwiftRuntimeCompat (library/db/failure_routed.txt), marked witnesses or not.
        "imports_failure": bool(imports),
        "marked": len(plan),
        "kinds": {k: sum(1 for w in plan if w["kind"] == v) for k, v in
                  (("name", E.W_NAME), ("param", E.W_PARAM), ("unsupported", E.W_UNSUPPORTED))},
        "unsupported": sorted({w["text"] for w in plan if w["kind"] == E.W_UNSUPPORTED}),
        "records": hex(changed[0][0]) if changed else None,
        "input_sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
        "output_sha256": hashlib.sha256(dst.read_bytes()).hexdigest(),
    }


def main(argv: list[str]) -> int:
    args = [a for a in argv if not a.startswith("--manifest")]
    manifest = next((argv[i + 1] for i, a in enumerate(argv) if a == "--manifest"), None)
    if manifest:
        args.remove(manifest)
    if len(args) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        r = mark(Path(args[0]), Path(args[1]))
    except Exception as e:                              # EngineError, struct.error
        print(f"failure_witness: {e}", file=sys.stderr)
        return 1
    if manifest:
        Path(manifest).write_text(json.dumps(r, indent=1))
    if r["unsupported"]:
        print(f"failure_witness: unsupported Failure witnesses: {r['unsupported']}", file=sys.stderr)
        return 3
    print({k: r[k] for k in ("imports_failure", "marked", "kinds", "unsupported", "records")})
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
