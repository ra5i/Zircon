"""Clear SG_READ_ONLY on a Mach-O segment (normally __DATA_CONST).

Binaries built for newer OS releases place Objective-C metadata such as
__objc_protorefs in __DATA_CONST with SG_READ_ONLY (0x10), which makes dyld
re-protect the segment read-only after fixups. The Objective-C runtime of iOS
16 rewrites protocol references in place while mapping an image and faults on
such a page. Clearing the flag leaves the segment writable (a hardening
difference only); nothing else in the file changes. The output must be re-signed.

Usage: python -m core.zircon.segment_flags <in> <out> [--segment __DATA_CONST]
"""
from __future__ import annotations

import hashlib
import json
import struct
import sys
from pathlib import Path

LC_SEGMENT_64 = 0x19
SG_READ_ONLY = 0x10


def clear_read_only(src: Path, dst: Path, segment: str = "__DATA_CONST") -> dict:
    buf = bytearray(src.read_bytes())
    magic, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IiiIIIII", buf, 0)
    if magic != 0xFEEDFACF:
        raise ValueError("not a thin 64-bit Mach-O")
    off, edits = 32, []
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", buf, off)
        if cmd == LC_SEGMENT_64 and buf[off + 8:off + 24].rstrip(b"\0").decode() == segment:
            flags = struct.unpack_from("<I", buf, off + 68)[0]
            if flags & SG_READ_ONLY:
                struct.pack_into("<I", buf, off + 68, flags & ~SG_READ_ONLY)
                edits.append({"segment": segment, "flags_offset": off + 68, "before": hex(flags), "after": hex(flags & ~SG_READ_ONLY)})
        off += size
    dst.write_bytes(buf)
    return {"edits": edits, "input_sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
            "output_sha256": hashlib.sha256(bytes(buf)).hexdigest()}


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser(); ap.add_argument("src"); ap.add_argument("dst"); ap.add_argument("--segment", default="__DATA_CONST")
    ap.add_argument("--manifest")
    a = ap.parse_args()
    r = clear_read_only(Path(a.src), Path(a.dst), a.segment)
    if a.manifest: Path(a.manifest).write_text(json.dumps(r, indent=1))
    print(r["edits"] or "no SG_READ_ONLY flag set")
