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
    def target(v: int) -> int:
        t = _rebase_target(v)
        return t + img.b.imagebase if t < img.b.imagebase else t   # 64_OFFSET: offset from image base
    proto = target(img.u64(slot))
    name = img.cstr(target(img.u64(proto + 8)))              # protocol_t.mangledName
    if name.startswith("_TtP") and name.endswith("_"):
        return (name[4:-1] + "P").encode()           # Swift @objc protocol
    if not name.isidentifier():
        raise DowngradeError(f"unexpected protocol name {name!r}")
    return f"So{len(name)}{name}P".encode()


def _parse_one(img: Image, start: int, end: int):
    """Parse the NUL-terminated mangled name at `start`; return (length, items,
    ref_starts) or None when it is not a valid name (absolute reference, or no
    terminator before `end`). items: ('b', bytes) or ('ref', kind, target_va)."""
    o = img.off(start)
    i, items, ref_starts = 0, [], set()
    while start + i < end:
        c = img.raw[o + i]
        if c == 0:
            return i, items, ref_starts
        if c in VALID_REF_KINDS:
            rel = struct.unpack_from("<i", img.raw, o + i + 1)[0]
            ref_starts.add(start + i)
            items.append(("ref", c, start + i + 1 + rel)); i += 5
        elif c == 0xFF or chr(c) in MANGLING_CHARS:     # 0xFF: alignment padding
            items.append(("b", bytes([c]))); i += 1
        else:
            return None                                  # not a mangled name
    return None


# Symbolic reference kinds the Swift demangler defines (Demangler.cpp):
# context (direct, indirect), accessor function, extended existential shapes,
# Objective-C protocol.
VALID_REF_KINDS = {0x01, 0x02, 0x09, 0x0A, 0x0B, 0x0C}
MANGLING_CHARS = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_$")


def _objc_refs(img: Image, typeref, protorefs) -> list[int]:
    """Addresses of 0x0c bytes in __swift5_typeref that are ObjC-protocol
    symbolic references: 0x0c, rel32 -> 4-byte record, rel32 -> protorefs slot."""
    va, size, _ = typeref
    o = img.off(va); data = bytes(img.raw[o:o + size])
    plo, psize, _ = protorefs
    out, i = [], data.find(b"\x0c")
    while i != -1 and i + 5 <= len(data):
        t = va + i + 1 + struct.unpack_from("<i", data, i + 1)[0]
        try:
            if t % 4 == 0:
                slot = t + img.i32(t)
                if plo <= slot < plo + psize and (slot - plo) % 8 == 0:
                    out.append(va + i)
        except (DowngradeError, struct.error):
            pass
        i = data.find(b"\x0c", i + 1)
    return out


# Sections made only of Swift metadata records whose 32-bit relative pointers to
# mangled names sit at known places; every word there that lands on a name is a
# reference (flags and counts are small and cannot reach __swift5_typeref).
METADATA_SECTIONS = {"__swift5_fieldmd", "__swift5_assocty", "__swift5_capture", "__swift5_builtin",
                     "__swift5_mpenum", "__constg_swiftt"}
# General constant data: arbitrary bytes, so a word that happens to land on a name
# is only a reference in a known record layout (see _structured).
DATA_SECTIONS = {"__const", "__data"}


class Refs:
    """32-bit relative pointers to mangled names in [lo, hi), found by record layout
    rather than by any word that happens to land there. Words inside strings,
    exception tables, unwind info or other names are never references."""

    def __init__(self, img: Image, lo: int, hi: int):
        self.img, self.lo, self.hi = img, lo, hi
        meta_t, meta_s, data_t, data_s, data_next = [], [], [], [], []
        self.cstring = img.section("__TEXT", "__cstring")
        self.writable = [(sg.virtual_address, sg.virtual_address + sg.virtual_size) for sg in img.b.segments
                         if sg.name.startswith("__DATA") or sg.name == "__AUTH"]
        for va, size, off, seg, name in img.secs:
            if name in CODE_SECTIONS or off == 0 or not (name in METADATA_SECTIONS or name in DATA_SECTIONS):
                continue
            first = (va + 3) & ~3
            n = (va + size - first) // 4
            if n <= 0:
                continue
            o = off + (first - va)
            words = np.frombuffer(bytes(img.raw[o:o + 4 * n]), dtype="<i4").astype(np.int64)
            addrs = first + 4 * np.arange(n, dtype=np.int64)
            t = addrs + words
            hit = (t >= lo) & (t < hi)
            if name in METADATA_SECTIONS:
                meta_t.append(t[hit]); meta_s.append(addrs[hit])
            else:
                nxt = np.append(words[1:], 0)
                data_t.append(t[hit]); data_s.append(addrs[hit]); data_next.append(nxt[hit])
        cat = lambda xs: np.concatenate(xs) if xs else np.array([], dtype=np.int64)
        self.meta_t, self.meta_s = cat(meta_t), cat(meta_s)
        self.data_t, self.data_s, self.data_next = cat(data_t), cat(data_s), cat(data_next)
        self.data_set = set(self.data_s.tolist())
        self._candidates = np.unique(np.concatenate([self.meta_t, self.data_t]))

    def candidates(self) -> np.ndarray:
        """Sorted possible name starts (each must still be confirmed by sources())."""
        return self._candidates

    def _word_target(self, va: int):
        try:
            return va + self.img.i32(va)
        except (DowngradeError, struct.error):
            return None

    def _keypath(self, src: int) -> bool:
        """`src` is the root or leaf type name of a key path pattern:
        {once cache (data), root name, leaf name, KVC string (0 or __cstring)}."""
        for root in (src, src - 4):
            leaf, kvc, once = root + 4, root + 8, root - 4
            if not all(a in self.data_set for a in (root, leaf)):
                continue
            k = self.img.i32(kvc) if self._word_target(kvc) is not None else None
            kvc_ok = k == 0 or (self.cstring and self.cstring[0] <= kvc + k < self.cstring[0] + self.cstring[1])
            o = self._word_target(once)
            once_ok = o is not None and any(a <= o < b for a, b in self.writable)
            if kvc_ok and once_ok:
                return True
        return False

    def sources(self, start: int, length: int) -> list[tuple[int, bool]]:
        """(word address, has a length field after it) for each reference to the
        name at `start` of `length` bytes."""
        out = [(int(s), False) for s in self.meta_s[self.meta_t == start].tolist()]
        sel = self.data_t == start
        for s, nx in zip(self.data_s[sel].tolist(), self.data_next[sel].tolist()):
            if nx in (length, -length):
                out.append((s, True))                   # {relative name, length}: demangling caches
            elif self._keypath(s):
                out.append((s, False))
        return out


def _only_these_changed(before: Image, after: Image, allowed: list[tuple[int, int]]) -> None:
    """Refuse the output if any byte of the original segments changed outside
    the intended edits (a reference rewritten in the wrong place would corrupt
    code, strings or another name)."""
    ok = sorted(allowed)
    for seg in before.b.segments:
        if seg.name in ("__LINKEDIT", "__PAGEZERO") or seg.file_size == 0:
            continue
        a = np.frombuffer(bytes(before.raw[seg.file_offset:seg.file_offset + seg.file_size]), dtype=np.uint8)
        o = after.off(seg.virtual_address) if seg.name != "__TEXT" else 0
        b = np.frombuffer(bytes(after.raw[o:o + seg.file_size]), dtype=np.uint8)
        diff = np.nonzero(a != b)[0]
        if seg.name == "__TEXT":                      # load commands change when a segment is added
            first_sec = min((s.offset for s in before.b.sections if s.offset), default=0)
            diff = diff[diff >= first_sec]
        starts = np.array([x for x, _ in ok], dtype=np.int64)
        ends = np.array([x + n for x, n in ok], dtype=np.int64)
        vas = seg.virtual_address + diff.astype(np.int64)
        idx = np.searchsorted(starts, vas, side="right") - 1
        bad = vas[(idx < 0) | (vas >= ends[np.maximum(idx, 0)])]
        if len(bad):
            raise DowngradeError(f"{len(bad)} bytes changed outside the intended edits in {seg.name}, first at {int(bad[0]):#x}")


def remaining(path: Path) -> list[str]:
    """Referenced names in `path` that still hold an Objective-C protocol symbolic reference."""
    img = Image(path)
    typeref = img.section("__TEXT", "__swift5_typeref")
    protorefs = img.section("__DATA_CONST", "__objc_protorefs") or img.section("__DATA", "__objc_protorefs")
    if not typeref or not protorefs:
        return []
    end = typeref[0] + typeref[1]
    positions = _objc_refs(img, typeref, protorefs)
    if not positions:
        return []
    refs = Refs(img, typeref[0], end)
    return [hex(s0) for s0, _parsed in _names_holding(img, refs, positions, end)[0].items()]


def _names_holding(img: Image, refs: Refs, positions: list[int], end: int):
    """Referenced names whose parse passes through each 0x0c position. The linker
    merges a name into the tail of a longer one, so one reference can belong to
    several names; each needs its own rewrite. Returns ({start: (length, items, sources)},
    [positions no referenced name holds])."""
    starts = refs.candidates()
    names, unreferenced = {}, []
    for p in positions:
        idx = int(np.searchsorted(starts, p, side="right"))
        found = False
        for s0 in reversed(starts[max(0, idx - 256):idx].tolist()):
            if s0 in names:
                found |= p in names[s0][3]
                continue
            parsed = _parse_one(img, s0, end)
            if not parsed or p not in parsed[2]:
                continue
            src = refs.sources(s0, parsed[0])
            if src:
                names[s0] = (parsed[0], parsed[1], src, parsed[2])
                found = True
        if not found:
            unreferenced.append(hex(p))
    return {k: (v[0], v[1], v[2]) for k, v in names.items()}, unreferenced


def downgrade(src: Path, dst: Path) -> dict:
    img = Image(src)
    typeref = img.section("__TEXT", "__swift5_typeref")
    protorefs = img.section("__DATA_CONST", "__objc_protorefs") or img.section("__DATA", "__objc_protorefs")
    if not typeref or not protorefs:
        raise DowngradeError("no __swift5_typeref or __objc_protorefs")
    end = typeref[0] + typeref[1]
    positions = _objc_refs(img, typeref, protorefs)
    refs = Refs(img, typeref[0], end)
    names, unreferenced = _names_holding(img, refs, positions, end)

    rewrites = []                                   # (old_va, old_len, new_items)
    for start, (length, items, _src) in sorted(names.items()):
        # Substitution indices: the symbolic reference adds one substitution
        # (the protocol). "So<n>NameP" adds one as well (So is a standard
        # substitution), so later back-references keep their meaning. A Swift
        # @objc protocol written as "<module><name>P" also adds its module, so
        # it is only allowed when no back-reference ('A') follows it.
        new, swift_seen = [], False
        for it in items:
            if it[0] == "ref" and it[1] == 0x0C:
                text = _protocol_text(img, it[2], protorefs)
                swift_seen |= not text.startswith(b"So")
                new.append(("b", text))
            else:
                if swift_seen and it[0] == "b" and it[1] == b"A":
                    raise DowngradeError(f"back-reference after a Swift @objc protocol in name at {start:#x}")
                new.append(it)
        rewrites.append((start, length, new))
    if not rewrites:
        dst.write_bytes(img.raw)
        return {"rewritten": 0, "unreferenced": unreferenced}

    # Free space: zero padding after the last section of __TEXT.
    text = img.b.get_segment("__TEXT")
    end_used = max(s.virtual_address + s.size for s in text.sections)
    free_va, free_end = (end_used + 3) & ~3, text.virtual_address + text.file_size
    # +1 per name: each starts 2-byte aligned, because witness tables point at
    # associated-type names with bit 0 set as a tag (the name address must be even).
    need = sum(sum(len(it[1]) if it[0] == "b" else 5 for it in new) + 2 for _, _, new in rewrites)
    segment_added = None
    if free_va + need > free_end:
        # Not enough padding: add a read-only segment __ZRNAMES before
        # __LINKEDIT (LIEF moves __LINKEDIT; every address before it is kept,
        # so the parsed names and references above stay valid).
        size = (need + 0x3FFF) & ~0x3FFF
        seg = lief.MachO.SegmentCommand("__ZRNAMES", [0] * size)
        seg.init_protection = seg.max_protection = 1           # r--
        tmp = dst.with_suffix(".zrnames")
        img.b.add(seg)
        img.b.write(str(tmp))
        img = Image(tmp)
        tmp.unlink()
        s = img.b.get_segment("__ZRNAMES")
        if s is None or s.file_size < need:
            raise DowngradeError("could not add the __ZRNAMES segment")
        free_va, free_end = s.virtual_address, s.virtual_address + s.file_size
        segment_added = {"segment": "__ZRNAMES", "vmaddr": hex(free_va), "size": s.file_size}
    if any(img.raw[img.off(free_va):img.off(free_va) + need]):
        raise DowngradeError("space for the rewritten names is not zero")

    placed = {}                                     # old_va -> (new_va, old_len, new_len)
    cur = free_va
    for old, old_len, new in rewrites:
        cur = (cur + 1) & ~1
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

    # Redirect the references found by record layout (addresses before __LINKEDIT
    # are unchanged by adding __ZRNAMES).
    edits = []
    keys = np.array(sorted(placed), dtype=np.int64)
    for old, (new_va, old_len, new_len) in placed.items():
        for w_va, has_len in names[old][2]:
            o = img.off(w_va)
            struct.pack_into("<i", img.raw, o, new_va - w_va)
            e = {"ref": hex(w_va), "old": hex(old), "new": hex(new_va)}
            if has_len:
                nxt = struct.unpack_from("<i", img.raw, o + 4)[0]
                struct.pack_into("<i", img.raw, o + 4, new_len if nxt > 0 else -new_len)
                e["length"] = [nxt, new_len if nxt > 0 else -new_len]
            edits.append(e)
    # Absolute references: chained rebases (DYLD_CHAINED_PTR_64_OFFSET / _64) to a
    # name, as witness tables hold for associated types, tagged by +1. Rebases
    # are 8-byte aligned words outside __TEXT/__LINKEDIT with the bind bit clear.
    base = img.b.imagebase
    olds = set(placed)
    for seg in img.b.segments:
        if seg.name in ("__TEXT", "__LINKEDIT", "__PAGEZERO", "__ZRNAMES") or seg.file_size == 0:
            continue
        o, n = seg.file_offset, seg.file_size // 8
        words = np.frombuffer(bytes(img.raw[o:o + 8 * n]), dtype="<u8")
        rebase = (words >> np.uint64(63)) == 0
        tgt = (words & np.uint64(0xFFFFFFFFF)).astype(np.int64)
        tgt = np.where(tgt < base, tgt + base, tgt)
        cand = rebase & (np.isin(tgt, keys) | np.isin(tgt - 1, keys)) & ((words >> np.uint64(36)) & np.uint64(0xFF) == 0)
        for k in np.nonzero(cand)[0].tolist():
            w = int(words[k]); t = int(tgt[k]); tag = 0 if t in olds else 1
            new_t = placed[t - tag][0] + tag
            enc = new_t - base if (w & 0xFFFFFFFFF) < base else new_t
            nw = (w & ~0xFFFFFFFFF) | enc
            struct.pack_into("<Q", img.raw, o + 8 * k, nw)
            edits.append({"abs_ref": hex(seg.virtual_address + 8 * k), "old": hex(t), "new": hex(new_t),
                          "before": f"{w:#018x}", "after": f"{nw:#018x}"})
    allowed = [(int(e["ref"], 16), 8 if "length" in e else 4) for e in edits if "ref" in e]
    allowed += [(int(e["abs_ref"], 16), 8) for e in edits if "abs_ref" in e]
    allowed.append((free_va, cur - free_va))
    _only_these_changed(Image(src), img, allowed)
    dst.write_bytes(img.raw)
    left = remaining(dst)
    if left:
        raise DowngradeError(f"{len(left)} referenced names still hold an Objective-C protocol reference: {left[:5]}")
    return {"rewritten": len(placed), "unreferenced": unreferenced, "segment_added": segment_added, "bytes_used": cur - free_va, "free_bytes": free_end - free_va,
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
