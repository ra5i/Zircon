"""Scoped availability override by editing outlined availability-gate thunks.

Swift/ObjC `#available(iOS X.Y)` checks in these
binaries compile to shared thunks:
    mov w0,#2 (iOS); mov w1,#X; mov w2,#Y; mov w3,#Z; b <availability helper>
Every call site for one version shares one thunk. Rewriting a thunk's required
version to `floor` (e.g. 16.0) makes exactly that version's checks pass inside
this binary. Nothing else changes: the OS, system frameworks, other binaries,
and UIDevice/User-Agent version reporting stay real.

Writes a NEW file plus a manifest; the caller must re-sign. Refuses if a
thunk is not exactly the expected pattern.
"""
from __future__ import annotations

import hashlib
import json
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from zircon.xref_scan import load, section  # noqa: E402


def _movz(rd: int, imm: int) -> int:
    return 0x52800000 | (imm << 5) | rd


def find_thunks(path: str) -> list[dict]:
    b, data = load(path)
    t = section(b, "__TEXT", "__text")
    w = data[t.offset:t.offset + t.size].view("<u4").astype(np.int64)
    mz = lambda rd: (w & 0xFFE0001F) == (0x52800000 | rd)
    m = mz(0)[:-4] & mz(1)[1:-3] & mz(2)[2:-2] & mz(3)[3:-1] & ((w[4:] & 0xFC000000) == 0x14000000)
    out = []
    for i in np.nonzero(m)[0].tolist():
        plat, maj, mnr, sub = ((int(w[i + k]) >> 5) & 0xFFFF for k in range(4))
        out.append({"vaddr": t.virtual_address + 4 * i, "file_offset": t.offset + 4 * i,
                    "platform": plat, "version": (maj, mnr, sub)})
    return out


def patch(src: str, dst: str, enable_up_to: tuple[int, int], floor: tuple[int, int] = (16, 0)) -> dict:
    """Make every iOS gate with required version <= enable_up_to pass (rewrite to floor)."""
    data = bytearray(Path(src).read_bytes())
    changes = []
    for th in find_thunks(src):
        if th["platform"] != 2:
            continue
        maj, mnr, sub = th["version"]
        if (maj, mnr) <= tuple(floor) or (maj, mnr) > tuple(enable_up_to):
            continue
        o = th["file_offset"]
        before = bytes(data[o:o + 16])
        expect = struct.pack("<4I", _movz(0, 2), _movz(1, maj), _movz(2, mnr), _movz(3, sub))
        if before != expect:
            raise RuntimeError(f"unexpected thunk bytes at {o:#x}")
        struct.pack_into("<3I", data, o + 4, _movz(1, floor[0]), _movz(2, floor[1]), _movz(3, 0))
        changes.append({"vaddr": hex(th["vaddr"]), "file_offset": o, "from": f"{maj}.{mnr}.{sub}",
                        "to": f"{floor[0]}.{floor[1]}.0", "before": before.hex(), "after": bytes(data[o:o + 16]).hex()})
    Path(dst).write_bytes(bytes(data))
    return {"tool": "zircon.gate_patch 0.1.0", "source_sha256": hashlib.sha256(Path(src).read_bytes()).hexdigest(),
            "output_sha256": hashlib.sha256(data).hexdigest(), "enable_up_to": list(enable_up_to),
            "floor": list(floor), "changes": changes, "note": "re-sign required"}


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst", nargs="?")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--enable-up-to")
    ap.add_argument("--manifest")
    a = ap.parse_args()
    if a.list:
        for th in find_thunks(a.src):
            print(hex(th["vaddr"]), th["platform"], "%d.%d.%d" % th["version"])
        sys.exit(0)
    up = tuple(int(x) for x in a.enable_up_to.split("."))
    m = patch(a.src, a.dst, up)
    if a.manifest:
        Path(a.manifest).write_text(json.dumps(m, indent=1))
    print(json.dumps({"changed": [c["from"] for c in m["changes"]], "output_sha256": m["output_sha256"]}))
