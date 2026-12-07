"""Reversible import edits for thin arm64 Mach-O files with LC_DYLD_CHAINED_FIXUPS.

Two operations, always writing a NEW file and a manifest:
  * retarget: add LC_LOAD_DYLIB <install_name> after the last load command and
    point the named imports' library ordinal at it;
  * weak:     set the weak_import bit on the named imports.
Only import-table bytes and the header/load-command area change. The caller
must re-sign the output (the existing signature becomes invalid).
Refuses (raises) on: fat input, missing chained fixups, an unexpected current
ordinal, insufficient header padding, or ordinal overflow.
"""
from __future__ import annotations

import hashlib
import json
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
LC_DYLD_CHAINED_FIXUPS = 0x80000034
DYLIB_CMDS = {0xC, 0x80000018, 0x8000001F, 0x20, 0x80000023}   # load, weak, reexport, lazy, upward
LC_LOAD_DYLIB = 0xC
LC_SYMTAB = 0x2


class RetargetError(Exception):
    pass


def _cmds(buf: bytes):
    magic, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<IiiIIIII", buf, 0)
    if magic != MH_MAGIC_64:
        raise RetargetError("not a thin little-endian 64-bit Mach-O")
    off = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", buf, off)
        yield off, cmd, size
        off += size


def _dylib_names(buf: bytes) -> list[str]:
    out = []
    for off, cmd, size in _cmds(buf):
        if cmd in DYLIB_CMDS:
            name_off = struct.unpack_from("<I", buf, off + 8)[0]
            raw = buf[off + name_off: off + size]
            out.append(raw.split(b"\0", 1)[0].decode())
    return out


def _first_section_offset(buf: bytes) -> int:
    best = None
    for off, cmd, size in _cmds(buf):
        if cmd == LC_SEGMENT_64:
            nsects = struct.unpack_from("<I", buf, off + 64)[0]
            for k in range(nsects):
                s = off + 72 + 80 * k
                foff = struct.unpack_from("<I", buf, s + 48)[0]
                ssize = struct.unpack_from("<Q", buf, s + 40)[0]
                if foff and ssize:
                    best = foff if best is None else min(best, foff)
    if best is None:
        raise RetargetError("no sections found")
    return best


def _imports(buf: bytes):
    """Yield (entry_file_offset, fmt, ordinal, weak, name) for every chained import."""
    for off, cmd, size in _cmds(buf):
        if cmd == LC_DYLD_CHAINED_FIXUPS:
            dataoff = struct.unpack_from("<I", buf, off + 8)[0]
            break
    else:
        raise RetargetError("no LC_DYLD_CHAINED_FIXUPS")
    _, _, imp_off, sym_off, count, fmt, sym_fmt = struct.unpack_from("<7I", buf, dataoff)
    if sym_fmt != 0:
        raise RetargetError("compressed symbol strings not supported")
    width = {1: 4, 2: 8, 3: 16}.get(fmt)
    if width is None:
        raise RetargetError(f"unknown imports_format {fmt}")
    base, syms = dataoff + imp_off, dataoff + sym_off
    for i in range(count):
        e = base + width * i
        if fmt in (1, 2):
            w = struct.unpack_from("<I", buf, e)[0]
            ordn, weak, noff = w & 0xFF, (w >> 8) & 1, w >> 9
            if ordn >= 0xF0:
                ordn -= 0x100          # special negative ordinals
        else:
            w = struct.unpack_from("<Q", buf, e)[0]
            ordn, weak, noff = w & 0xFFFF, (w >> 16) & 1, (w >> 32) & 0xFFFFFFFF
            if ordn >= 0xFFF0:
                ordn -= 0x10000
        end = buf.index(b"\0", syms + noff)
        yield e, fmt, ordn, weak, buf[syms + noff:end].decode()


def _set_ordinal(buf: bytearray, e: int, fmt: int, ordn: int):
    if fmt in (1, 2):
        if not 0 < ordn < 0xF0:
            raise RetargetError(f"ordinal {ordn} does not fit 8-bit import format")
        buf[e] = ordn
    else:
        struct.pack_into("<H", buf, e, ordn)


def _set_weak(buf: bytearray, e: int, fmt: int):
    if fmt in (1, 2):
        buf[e + 1] |= 0x01
    else:
        buf[e + 2] |= 0x01


def _symtab_undef(buf: bytes):
    """Yield (nlist_offset, name) for undefined external symbols (two-level ordinal in n_desc)."""
    for off, cmd, size in _cmds(buf):
        if cmd == LC_SYMTAB:
            symoff, nsyms, stroff, _ = struct.unpack_from("<4I", buf, off + 8)
            break
    else:
        return
    for i in range(nsyms):
        e = symoff + 16 * i
        n_strx, n_type = struct.unpack_from("<IB", buf, e)
        if (n_type & 0x0E) == 0 and (n_type & 0x01):        # N_UNDF | N_EXT
            end = buf.index(b"\0", stroff + n_strx)
            yield e, buf[stroff + n_strx:end].decode(errors="replace")


def edit(src: Path, dst: Path, symbols: list[str], expect_lib: str, mode: str,
         install_name: str | None = None, slot: str | None = None,
         slot_allowed: frozenset[str] = frozenset()) -> dict:
    """`slot` (retarget only): instead of appending a load command, rewrite the
    existing dylib command of `slot` (a library the target OS lacks) in place to
    load `install_name`. Every import still bound to `slot` must be weak and named
    in `slot_allowed` (names `install_name` does not export, so they stay NULL)."""
    data = Path(src).read_bytes()
    buf = bytearray(data)
    libs = _dylib_names(data)
    try:
        expect_ord = libs.index(expect_lib) + 1
    except ValueError:
        raise RetargetError(f"{expect_lib} is not linked")
    want = set(symbols)
    if not want:
        raise RetargetError("empty symbol list: refusing to write a no-op patch")
    hits = {}
    for e, fmt, ordn, weak, name in _imports(data):
        if name in want:
            if ordn != expect_ord:
                raise RetargetError(f"{name}: ordinal {ordn} != {expect_ord} ({expect_lib})")
            hits.setdefault(name, []).append((e, fmt))
    missing = want - set(hits)
    if missing:
        raise RetargetError(f"imports not found: {sorted(missing)}")
    changes = []
    new_ord = None
    if mode == "retarget" and install_name in libs:
        new_ord = libs.index(install_name) + 1          # already linked: reuse its ordinal
        changes.append({"what": "reuse existing LC_LOAD_DYLIB", "install_name": install_name, "ordinal": new_ord})
    elif mode == "retarget" and slot:
        if not install_name:
            raise RetargetError("retarget needs install_name")
        if slot not in libs:
            raise RetargetError(f"slot {slot} is not linked")
        slot_ord = libs.index(slot) + 1
        for e, fmt, ordn, weak, name in _imports(data):
            if ordn == slot_ord and (name in want or not weak or name not in slot_allowed):
                raise RetargetError(f"slot {slot} still has import {name} (weak={weak})")
        k = 0
        for off, cmd, size in _cmds(data):
            if cmd in DYLIB_CMDS:
                k += 1
                if k == slot_ord:
                    break
        name_b = install_name.encode() + b"\0"
        if 24 + len(name_b) > size:
            raise RetargetError(f"{install_name} does not fit the {size}-byte slot of {slot}")
        before = bytes(buf[off:off + size])
        lc = struct.pack("<IIIIII", LC_LOAD_DYLIB, size, 24, 2, 0x10000, 0x10000) + name_b
        buf[off:off + size] = lc + b"\0" * (size - len(lc))
        changes.append({"what": "reuse dylib load command of absent library", "slot": slot, "offset": off,
                        "size": size, "install_name": install_name, "ordinal": slot_ord,
                        "before": before.hex(), "after": bytes(buf[off:off + size]).hex()})
        new_ord = slot_ord
    elif mode == "retarget":
        if not install_name:
            raise RetargetError("retarget needs install_name")
        name_b = install_name.encode() + b"\0"
        cmdsize = (24 + len(name_b) + 7) & ~7
        _, _, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<IiiIIIII", data, 0)
        end = 32 + sizeofcmds
        if end + cmdsize > _first_section_offset(data):
            raise RetargetError("not enough header padding for a new load command")
        if any(buf[end:end + cmdsize]):
            raise RetargetError("header padding is not zero-filled")
        lc = struct.pack("<IIIIII", LC_LOAD_DYLIB, cmdsize, 24, 2, 0x10000, 0x10000) + name_b
        lc += b"\0" * (cmdsize - len(lc))
        buf[end:end + cmdsize] = lc
        struct.pack_into("<II", buf, 16, ncmds + 1, sizeofcmds + cmdsize)
        changes.append({"what": "add LC_LOAD_DYLIB", "offset": end, "size": cmdsize, "install_name": install_name})
        changes.append({"what": "header ncmds/sizeofcmds", "offset": 16, "before": [ncmds, sizeofcmds],
                        "after": [ncmds + 1, sizeofcmds + cmdsize]})
        new_ord = len(libs) + 1
    for name, entries in sorted(hits.items()):
        for e, fmt in entries:
            before = bytes(buf[e:e + {1: 4, 2: 8, 3: 16}[fmt]])
            if mode == "retarget":
                _set_ordinal(buf, e, fmt, new_ord)
            elif mode == "weak":
                _set_weak(buf, e, fmt)
            else:
                raise RetargetError(f"unknown mode {mode}")
            after = bytes(buf[e:e + len(before)])
            changes.append({"what": f"import {mode}", "symbol": name, "offset": e,
                            "before": before.hex(), "after": after.hex()})
    if mode == "retarget":
        # Keep the symbol table's two-level ordinal (n_desc high byte) consistent
        # with the chained imports, so nm/otool and any n_desc reader agree.
        for e, name in _symtab_undef(data):
            if name in want:
                desc_off = e + 6
                before = bytes(buf[desc_off:desc_off + 2])
                if buf[desc_off + 1] != (expect_ord & 0xFF):
                    raise RetargetError(f"{name}: n_desc ordinal {buf[desc_off+1]} != {expect_ord}")
                buf[desc_off + 1] = new_ord
                changes.append({"what": "nlist n_desc ordinal", "symbol": name, "offset": desc_off,
                                "before": before.hex(), "after": bytes(buf[desc_off:desc_off + 2]).hex()})
    Path(dst).write_bytes(bytes(buf))
    return {"tool": "zircon.import_retarget 0.1.0", "mode": mode, "source": str(src),
            "source_sha256": hashlib.sha256(data).hexdigest(), "output": str(dst),
            "output_sha256": hashlib.sha256(buf).hexdigest(), "expect_lib": expect_lib,
            "old_ordinal": expect_ord, "new_ordinal": new_ord, "changes": changes,
            "note": "output signature is invalid until re-signed"}


LC_LOAD_WEAK_DYLIB = 0x80000018


def weaken_library(src: Path, dst: Path, install_name: str) -> dict:
    """Turn `LC_LOAD_DYLIB <install_name>` into `LC_LOAD_WEAK_DYLIB`, so the
    image still loads when that library does not exist on the running OS.

    Weakening the library alone is not enough for safety: callers must also
    weaken (or retarget) every strong import from it, so nothing is left bound
    to an address that cannot exist. The caller is responsible for that step.
    """
    data = Path(src).read_bytes()
    buf = bytearray(data)
    for off, cmd, size in _cmds(data):
        if cmd in DYLIB_CMDS:
            name_off = struct.unpack_from("<I", data, off + 8)[0]
            name = data[off + name_off: off + size].split(b"\0", 1)[0].decode()
            if name != install_name:
                continue
            if cmd == LC_LOAD_WEAK_DYLIB:
                raise RetargetError(f"{install_name} is already weak-linked")
            if cmd != LC_LOAD_DYLIB:
                raise RetargetError(f"{install_name} uses load command {cmd:#x}; only LC_LOAD_DYLIB can be weakened")
            struct.pack_into("<I", buf, off, LC_LOAD_WEAK_DYLIB)
            Path(dst).write_bytes(bytes(buf))
            return {"tool": "zircon.import_retarget 0.1.0", "mode": "weaken-library", "source": str(src),
                    "source_sha256": hashlib.sha256(data).hexdigest(), "output": str(dst),
                    "output_sha256": hashlib.sha256(buf).hexdigest(), "install_name": install_name,
                    "changes": [{"what": "LC_LOAD_DYLIB -> LC_LOAD_WEAK_DYLIB", "offset": off,
                                 "before": f"{LC_LOAD_DYLIB:#x}", "after": f"{LC_LOAD_WEAK_DYLIB:#x}"}],
                    "note": "output signature is invalid until re-signed"}
    raise RetargetError(f"{install_name} is not linked")


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst")
    ap.add_argument("--symbols-file")
    ap.add_argument("--expect-lib", required=True)
    ap.add_argument("--mode", choices=["retarget", "weak", "weaken-library"], required=True)
    ap.add_argument("--install-name")
    ap.add_argument("--manifest")
    a = ap.parse_args()
    if a.mode == "weaken-library":
        m = weaken_library(Path(a.src), Path(a.dst), a.expect_lib)
        if a.manifest:
            Path(a.manifest).write_text(json.dumps(m, indent=1))
        print(json.dumps({k: m[k] for k in ("mode", "install_name", "output_sha256")}))
        sys.exit(0)
    if not a.symbols_file:
        ap.error("--symbols-file is required for retarget/weak")
    syms = [l.strip() for l in open(a.symbols_file) if l.strip()]
    m = edit(Path(a.src), Path(a.dst), syms, a.expect_lib, a.mode, a.install_name)
    if a.manifest:
        Path(a.manifest).write_text(json.dumps(m, indent=1))
    print(json.dumps({k: m[k] for k in ("mode", "old_ordinal", "new_ordinal", "output_sha256")}),
          f"changes={len(m['changes'])}")
