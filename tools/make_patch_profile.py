#!/usr/bin/env python3
"""Make a patcher profile (<name>-<version>.patch.json) from an original
decrypted .app and the ZIRCON-patched .app of the same build.

    make_patch_profile.py ORIGINAL.app PATCHED.app META.json OUT.patch.json

META.json: {"name", "id", "min_os", "set_minimum_os", "record"}; "record" holds
the evidence shown to users (results by environment, known issues).
Only Mach-O files whose content (excluding the code signature) differs are
recorded, as (offset, before, after) byte runs; nothing else of the app is
stored.  A binary whose body changed length (a segment was added) is recorded
as "pieces" instead: ranges copied from the original plus the changed bytes,
zlib-compressed.  ZIRCON frameworks present in PATCHED.app are listed by name,
and extensions left out of PATCHED.app are listed under "remove".
"""
import base64, hashlib, json, plistlib, struct, sys, zlib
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

def segments(d: bytes) -> list[tuple[bytes, int, int]]:
    out, n, off = [], struct.unpack_from("<I", d, 16)[0], 32
    for _ in range(n):
        cmd, size = struct.unpack_from("<II", d, off)
        if cmd == 0x19:
            name = d[off + 8:off + 24].rstrip(b"\0")
            fileoff, filesize = struct.unpack_from("<QQ", d, off + 40)
            out.append((name, fileoff, filesize))
        off += size
    return out

def pieces(a: bytes, b: bytes, block=32):
    """Describe b as copies from a plus literal bytes. Segments laid out the same in both are diffed in
    place; the rest of b (a new segment, a rebuilt __LINKEDIT) is matched against the rest of a."""
    same = set(segments(a))
    x = min([off for seg in segments(b) if seg not in same and seg[2] for off in [seg[1]]] + [len(b)])
    x = min(x, len(a))
    ops, lit = [], bytearray()
    def copy(off, n):
        if n <= 0: return
        if ops and ops[-1][0] == "copy" and ops[-1][1] + ops[-1][2] == off:
            ops[-1][2] += n
        else:
            ops.append(["copy", off, n])
    def data(chunk):
        if not chunk: return
        lit.extend(chunk)
        if ops and ops[-1][0] == "data":
            ops[-1][1] += len(chunk)
        else:
            ops.append(["data", len(chunk)])
    pos = 0
    for off, _before, after in runs(a[:x], b[:x]):
        copy(pos, off - pos); data(bytes.fromhex(after)); pos = off + len(after) // 2
    copy(pos, x - pos)
    index = {}
    for i in range(x, len(a) - block + 1, block):
        index.setdefault(a[i:i + block], i)
    i, pend = x, x
    while i <= len(b) - block:
        j = index.get(b[i:i + block])
        if j is None:
            i += 1
            continue
        while i > pend and j > x and a[j - 1] == b[i - 1]:     # grow the match backwards
            i, j = i - 1, j - 1
        n = block
        while i + n < len(b) and j + n < len(a) and a[j + n] == b[i + n]:
            n += 1
        data(b[pend:i]); copy(j, n)
        i = pend = i + n
    data(b[pend:])
    return ops, base64.b64encode(zlib.compress(bytes(lit), 9)).decode(), len(lit)

def main() -> None:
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
        spec = {"body_size": len(a), "original_sha256": hashlib.sha256(a).hexdigest(),
                "patched_sha256": hashlib.sha256(b).hexdigest()}
        if len(a) == len(b):
            spec["patches"] = runs(a, b)
            print(f"{rel}: {len(spec['patches'])} runs")
        else:
            ops, blob, n = pieces(a, b)
            spec.update(patched_size=len(b), pieces=ops, data=blob)
            print(f"{rel}: {len(ops)} pieces, {n} new bytes ({len(blob)} base64)")
        prof["binaries"][str(rel)] = spec
    for kind in ("PlugIns", "Extensions"):
        for ext in sorted((orig / kind).glob("*.appex")):
            if not (patched / kind / ext.name).exists():
                prof.setdefault("remove", []).append(f"{kind}/{ext.name}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(prof, indent=1) + "\n")
    print("wrote", dest)


if __name__ == "__main__":
    main()
