#!/usr/bin/env python3
"""Make a patcher profile (<name>-<version>.patch.json) from an original
decrypted .app and the ZIRCON-patched .app of the same build.

    make_patch_profile.py ORIGINAL.app PATCHED.app META.json OUT.patch.json

META.json: {"name", "id", "min_os", "set_minimum_os", "record"}; "record" holds
the evidence shown to users (results by environment, known issues).
Only Mach-O files whose content (excluding the code signature) differs are
recorded, as (offset, before, after) byte runs; nothing else of the app is
stored.  ZIRCON frameworks present in PATCHED.app are listed by name.
"""
import hashlib, json, plistlib, struct, sys
from pathlib import Path

def body(p: Path) -> bytes:
    d = p.read_bytes()
    if len(d) < 32 or struct.unpack_from("<I", d)[0] != 0xFEEDFACF:
        return b""
    n, off, cs = struct.unpack_from("<I", d, 16)[0], 32, len(d)
    for _ in range(n):
        cmd, size = struct.unpack_from("<II", d, off)
        if cmd == 0x1D:
            cs = struct.unpack_from("<I", d, off + 8)[0]
        off += size
    return d[:cs]

def unsigned(d: bytes) -> bytes:
    """The body with the fields a re-signature rewrites (LC_CODE_SIGNATURE size, __LINKEDIT sizes) zeroed."""
    d = bytearray(d)
    n, off = struct.unpack_from("<I", d, 16)[0], 32
    for _ in range(n):
        cmd, size = struct.unpack_from("<II", d, off)
        if cmd == 0x1D:
            struct.pack_into("<II", d, off + 8, 0, 0)
        elif cmd == 0x19 and d[off + 8:off + 18] == b"__LINKEDIT":
            struct.pack_into("<Q", d, off + 32, 0)              # vmsize
            struct.pack_into("<Q", d, off + 48, 0)              # filesize
        off += size
    return bytes(d)

def runs(a: bytes, b: bytes, gap=8, chunk=1 << 16):
    out = []
    for s in range(0, len(a), chunk):
        if a[s:s + chunk] == b[s:s + chunk]:
            continue
        for j in range(s, min(s + chunk, len(a))):
            if a[j] != b[j]:
                if out and out[-1][1] >= j - gap:
                    out[-1][1] = j + 1
                else:
                    out.append([j, j + 1])
    return [[s, a[s:e].hex(), b[s:e].hex()] for s, e in out]

orig, patched, meta, dest = map(Path, sys.argv[1:5])
m = json.loads(meta.read_text())
info = plistlib.loads((orig / "Info.plist").read_bytes())
prof = {"name": m["name"], "bundle_id": info["CFBundleIdentifier"], "version": info["CFBundleShortVersionString"],
        "build": info.get("CFBundleVersion"), "id": m["id"], "min_os": m["min_os"],
        "set_minimum_os": m.get("set_minimum_os"), "record": m["record"], "frameworks": [], "binaries": {}}
for f in sorted(patched.rglob("*")):
    rel = f.relative_to(patched)
    if f.is_dir() and f.suffix == ".framework" and f.name.startswith("Zircon"):
        prof["frameworks"].append(f.stem)
    if not f.is_file() or "_CodeSignature" in rel.parts or not (orig / rel).is_file():
        continue
    a, b = body(orig / rel), body(f)
    if not a or a == b or (len(a) == len(b) and unsigned(a) == unsigned(b)):
        continue                                     # unchanged, or only re-signed
    if len(a) != len(b):
        sys.exit(f"{rel}: body length changed; this profile format needs in-place patches")
    prof["binaries"][str(rel)] = {"body_size": len(a), "original_sha256": hashlib.sha256(a).hexdigest(),
                                  "patched_sha256": hashlib.sha256(b).hexdigest(), "patches": runs(a, b)}
    print(f"{rel}: {len(prof['binaries'][str(rel)]['patches'])} runs")
dest.parent.mkdir(parents=True, exist_ok=True)
dest.write_text(json.dumps(prof, indent=1) + "\n")
print("wrote", dest)
