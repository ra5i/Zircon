"""Minimal deterministic Mach-O header reader (Milestone 1 scope).

Reads only the header and load commands of each slice: CPU type, file type,
UUID, platform/minimum OS/SDK, encryption (cryptid) and code-signature
presence. Full load-command, symbol and dependency analysis is Milestone 2.
Never executes or modifies the file.
"""
from __future__ import annotations

import struct

MH_MAGIC, MH_CIGAM = 0xFEEDFACE, 0xCEFAEDFE
MH_MAGIC_64, MH_CIGAM_64 = 0xFEEDFACF, 0xCFFAEDFE
FAT_MAGIC, FAT_MAGIC_64 = 0xCAFEBABE, 0xCAFEBABF

CPU = {7: "x86", 0x01000007: "x86_64", 12: "arm", 0x0100000C: "arm64", 0x0200000C: "arm64_32"}
FILETYPE = {1: "object", 2: "execute", 6: "dylib", 7: "dylinker", 8: "bundle", 9: "dylib_stub",
            10: "dsym", 11: "kext_bundle"}
PLATFORM = {1: "macos", 2: "ios", 3: "tvos", 4: "watchos", 6: "maccatalyst", 7: "iossimulator",
            8: "tvossimulator", 9: "watchossimulator", 10: "driverkit", 11: "visionos"}

LC_UUID, LC_CODE_SIGNATURE = 0x1B, 0x1D
LC_ENCRYPTION_INFO, LC_ENCRYPTION_INFO_64 = 0x21, 0x2C
LC_VERSION_MIN_IPHONEOS, LC_BUILD_VERSION = 0x25, 0x32

MAX_HEADER_READ = 4 << 20   # load commands are tiny; cap the read


def _ver(v: int) -> str:
    return f"{v >> 16}.{(v >> 8) & 0xFF}.{v & 0xFF}"


def is_macho_magic(head: bytes) -> bool:
    if len(head) < 4:
        return False
    m = struct.unpack(">I", head[:4])[0]
    return m in (MH_MAGIC, MH_CIGAM, MH_MAGIC_64, MH_CIGAM_64, FAT_MAGIC, FAT_MAGIC_64)


def _parse_thin(f, offset: int) -> dict:
    f.seek(offset)
    hdr = f.read(32)
    magic = struct.unpack("<I", hdr[:4])[0]
    if magic == MH_MAGIC_64:
        e, is64 = "<", True
    elif magic == MH_MAGIC:
        e, is64 = "<", False
    elif magic == MH_CIGAM_64:
        e, is64 = ">", True
    elif magic == MH_CIGAM:
        e, is64 = ">", False
    else:
        return {"error": "bad-thin-magic"}
    cputype, cpusub, filetype, ncmds, sizeofcmds, flags = struct.unpack(e + "iiIIII", hdr[4:28])
    hsize = 32 if is64 else 28
    out = {"cpu": CPU.get(cputype, f"cpu-{cputype:#x}"), "cpusubtype": cpusub & 0x00FFFFFF,
           "filetype": FILETYPE.get(filetype, f"type-{filetype}"), "flags": f"{flags:#010x}",
           "ncmds": ncmds, "uuid": None, "platform": None, "minos": None, "sdk": None,
           "cryptid": None, "code_signature": False}
    if sizeofcmds > MAX_HEADER_READ:
        out["error"] = "load-commands-too-large"
        return out
    f.seek(offset + hsize)
    cmds = f.read(sizeofcmds)
    pos = 0
    for _ in range(ncmds):
        if pos + 8 > len(cmds):
            out["error"] = "truncated-load-commands"
            break
        cmd, size = struct.unpack(e + "II", cmds[pos:pos + 8])
        if size < 8 or pos + size > len(cmds):
            out["error"] = "bad-load-command-size"
            break
        body = cmds[pos:pos + size]
        if cmd == LC_UUID and size >= 24:
            u = body[8:24].hex().upper()
            out["uuid"] = f"{u[:8]}-{u[8:12]}-{u[12:16]}-{u[16:20]}-{u[20:]}"
        elif cmd == LC_BUILD_VERSION and size >= 24:
            plat, minos, sdk = struct.unpack(e + "III", body[8:20])
            out.update(platform=PLATFORM.get(plat, f"platform-{plat}"), minos=_ver(minos), sdk=_ver(sdk))
        elif cmd == LC_VERSION_MIN_IPHONEOS and size >= 16 and out["minos"] is None:
            v, s = struct.unpack(e + "II", body[8:16])
            out.update(platform="ios", minos=_ver(v), sdk=_ver(s))
        elif cmd in (LC_ENCRYPTION_INFO, LC_ENCRYPTION_INFO_64) and size >= 20:
            out["cryptid"] = struct.unpack(e + "I", body[16:20])[0]
        elif cmd == LC_CODE_SIGNATURE:
            out["code_signature"] = True
        pos += size
    return out


def parse_macho(path) -> dict:
    """Return {"fat": bool, "slices": [...]} or {"error": ...}."""
    try:
        with open(path, "rb") as f:
            head = f.read(8)
            if not is_macho_magic(head):
                return {"error": "not-macho"}
            magic = struct.unpack(">I", head[:4])[0]
            if magic in (FAT_MAGIC, FAT_MAGIC_64):
                nfat = struct.unpack(">I", head[4:8])[0]
                if nfat > 64:
                    # 0xCAFEBABE is also the Java class magic.
                    return {"error": "fat-arch-count-implausible (possibly Java class file)"}
                slices = []
                for i in range(nfat):
                    if magic == FAT_MAGIC:
                        f.seek(8 + i * 20)
                        _, _, off, size, _ = struct.unpack(">iiIII", f.read(20))
                    else:
                        f.seek(8 + i * 32)
                        _, _, off, size, _, _ = struct.unpack(">iiQQII", f.read(32))
                    try:
                        s = _parse_thin(f, off)
                    except struct.error:
                        s = {"error": "truncated-slice"}
                    s["offset"], s["size"] = off, size
                    slices.append(s)
                return {"fat": True, "slices": slices}
            return {"fat": False, "slices": [_parse_thin(f, 0)]}
    except (OSError, struct.error) as ex:
        return {"error": f"parse-failed: {ex.__class__.__name__}"}
