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
zero padding at the end of the __TEXT segment (its other symbolic references
re-based), and every 32-bit relative pointer to the old name is redirected.
A {relative offset, length} pair (mangled-name references used by
__swift_instantiateConcreteTypeFromMangledName) also gets the new length.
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

import lief
import numpy as np

lief.logging.disable()

CODE_SECTIONS = {"__text", "__stubs", "__auth_stubs", "__stub_helper", "__objc_stubs"}


class DowngradeError(Exception):
    pass


class Image:
    def __init__(self, path: Path):
        self.raw = bytearray(path.read_bytes())
        b = lief.MachO.parse(str(path))
        if b is None or b.size != 1:
            raise DowngradeError("expected a thin Mach-O")
        self.b = b.at(0)
        self.secs = [(s.virtual_address, s.size, s.offset, s.segment.name, s.name) for s in self.b.sections]

    def off(self, va: int) -> int:
        for seg in self.b.segments:
            if seg.virtual_address <= va < seg.virtual_address + seg.file_size:
                return seg.file_offset + (va - seg.virtual_address)
        raise DowngradeError(f"address {va:#x} not file-backed")

    def i32(self, va: int) -> int:
        return struct.unpack_from("<i", self.raw, self.off(va))[0]

    def u64(self, va: int) -> int:
        return struct.unpack_from("<Q", self.raw, self.off(va))[0]

    def cstr(self, va: int) -> str:
        o = self.off(va)
        return bytes(self.raw[o:self.raw.index(0, o)]).decode()

    def section(self, seg: str, name: str):
        for va, size, off, sg, nm in self.secs:
            if sg == seg and nm == name:
                return va, size, off
        return None


def _rebase_target(v: int) -> int:
    # DYLD_CHAINED_PTR_64 / 64_OFFSET rebase: low 36 bits target, top 8 bits high8.
    if v >> 63:
        raise DowngradeError("protocol slot is a bind, not a rebase")
    return (v & 0xFFFFFFFFF) | (((v >> 36) & 0xFF) << 56)


def _protocol_text(img: Image, record_va: int, protorefs) -> bytes:
    slot = record_va + img.i32(record_va)
    plo, psize, _ = protorefs
    if not (plo <= slot < plo + psize):
        raise DowngradeError(f"record {record_va:#x} does not point into __objc_protorefs")
    proto = _rebase_target(img.u64(slot))
    if proto < img.b.imagebase:
        proto += img.b.imagebase                     # 64_OFFSET form: offset from image base
    name = img.cstr(_rebase_target(img.u64(proto + 8)))      # protocol_t.mangledName
    if name.startswith("_TtP") and name.endswith("_"):
        return (name[4:-1] + "P").encode()           # Swift @objc protocol
    if not name.isidentifier():
        raise DowngradeError(f"unexpected protocol name {name!r}")
    return f"So{len(name)}{name}P".encode()


def _parse_names(img: Image, va: int, size: int):
    """Yield (start_va, length, items) for each NUL-terminated mangled name;
    items are ('b', bytes) text or ('ref', kind, target_va)."""
    data = img.raw[img.off(va):img.off(va) + size]
    i = 0
    while i < len(data):
        start, items = i, []
        while i < len(data) and data[i] != 0:
            c = data[i]
            if 1 <= c <= 0x17:
                rel = struct.unpack_from("<i", data, i + 1)[0]
                items.append(("ref", c, va + i + 1 + rel)); i += 5
            elif 0x18 <= c <= 0x1F:
                raise DowngradeError(f"absolute symbolic reference in name at {va + start:#x}")
            else:
                items.append(("b", bytes([c]))); i += 1
        yield va + start, i - start, items
        i += 1


def downgrade(src: Path, dst: Path) -> dict:
    img = Image(src)
    typeref = img.section("__TEXT", "__swift5_typeref")
    protorefs = img.section("__DATA_CONST", "__objc_protorefs") or img.section("__DATA", "__objc_protorefs")
    if not typeref or not protorefs:
        raise DowngradeError("no __swift5_typeref or __objc_protorefs")

    rewrites = []                                   # (old_va, old_len, items, new_items)
    for start, length, items in _parse_names(img, typeref[0], typeref[1]):
        if not any(it[0] == "ref" and it[1] == 0x0C for it in items):
            continue
        new, seen = [], False
        for it in items:
            if it[0] == "ref" and it[1] == 0x0C:
                new.append(("b", _protocol_text(img, it[2], protorefs))); seen = True
            else:
                if seen and it[0] == "b" and it[1] in (b"A",):
                    raise DowngradeError(f"substitution after rewritten protocol in name at {start:#x}")
                new.append(it)
        rewrites.append((start, length, new))
    if not rewrites:
        return {"rewritten": 0}

    # Free space: zero padding after the last section of __TEXT.
    text = img.b.get_segment("__TEXT")
    end_used = max(s.virtual_address + s.size for s in text.sections)
    free_va, free_end = (end_used + 3) & ~3, text.virtual_address + text.file_size
    need = sum(sum(len(it[1]) if it[0] == "b" else 5 for it in new) + 1 for _, _, new in rewrites)
    if free_va + need > free_end:
        raise DowngradeError(f"need {need} bytes, __TEXT padding has {free_end - free_va}")
    if any(img.raw[img.off(free_va):img.off(free_va) + need]):
        raise DowngradeError("__TEXT padding is not zero")

    placed = {}                                     # old_va -> (new_va, old_len, new_len)
    cur = free_va
    for old, old_len, new in rewrites:
        pos, out = cur, bytearray()
        for it in new:
            if it[0] == "b":
                out += it[1]
            else:
                field = pos + len(out) + 1
                out += bytes([it[1]]) + struct.pack("<i", it[2] - field)
        out += b"\0"
        o = img.off(pos)
        img.raw[o:o + len(out)] = out
        placed[old] = (pos, old_len, len(out) - 1)
        cur += len(out)

    # Redirect relative pointers (4-byte aligned words outside code sections).
    refs = {old: [] for old in placed}
    keys = np.array(sorted(placed), dtype=np.int64)
    for va, size, off, seg, name in img.secs:
        if seg not in ("__TEXT", "__DATA_CONST", "__DATA", "__AUTH_CONST") or name in CODE_SECTIONS or off == 0:
            continue
        first = (va + 3) & ~3
        n = (va + size - first) // 4
        if n <= 0:
            continue
        o = off + (first - va)
        words = np.frombuffer(bytes(img.raw[o:o + 4 * n]), dtype="<i4").astype(np.int64)
        addrs = first + 4 * np.arange(n, dtype=np.int64)
        hit = np.isin(addrs + words, keys)
        for w_va, t in zip(addrs[hit].tolist(), (addrs + words)[hit].tolist()):
            refs[t].append(w_va)
    edits = []
    for old, (new_va, old_len, new_len) in placed.items():
        if not refs[old]:
            raise DowngradeError(f"no reference to name at {old:#x}")
        for w_va in refs[old]:
            o = img.off(w_va)
            struct.pack_into("<i", img.raw, o, new_va - w_va)
            e = {"ref": hex(w_va), "old": hex(old), "new": hex(new_va)}
            nxt = struct.unpack_from("<i", img.raw, o + 4)[0]
            if nxt in (old_len, -old_len):
                struct.pack_into("<i", img.raw, o + 4, new_len if nxt > 0 else -new_len)
                e["length"] = [nxt, new_len if nxt > 0 else -new_len]
            edits.append(e)
    dst.write_bytes(img.raw)
    return {"rewritten": len(placed), "bytes_used": cur - free_va, "free_bytes": free_end - free_va,
            "references": len(edits), "edits": edits,
            "names": [{"old": hex(o), "new": hex(n), "old_len": ol, "new_len": nl} for o, (n, ol, nl) in placed.items()],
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
