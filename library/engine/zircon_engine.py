"""Zircon universal engine: make an app built for a newer iOS load on an older one, without a
per-build profile. Pure Python (standard library only) so it runs on a jailbroken iPhone as well as
on macOS or Linux. Shipped in Zircon Libraries (usr/share/zircon/engine) so it improves with every
Libraries update; the zircon patcher uses it for builds it has no profile for.

For each Mach-O it is given (the app executable, its frameworks and extensions), in place:

1. Swift type names that hold an Objective-C protocol symbolic reference (byte 0x0c, which the iOS 16
   Swift runtime cannot resolve) are rewritten in their textual form into free space at the end of
   __TEXT, or into a new read-only segment __ZRNAMES inserted before __LINKEDIT. References to a name
   are found by record layout only (Swift metadata records, {name, length} demangling caches, key path
   patterns, and chained-fixup rebases), never by a word that merely lands on a name.
2. Every import is checked against the target iOS (the symbol database in Zircon Libraries, and on an
   iPhone the running system itself): an import the target lacks is pointed at the one target-iOS
   library that does export it, or at a Zircon framework that provides it; if nothing provides it the
   import is made weak (it binds to NULL) and reported as unresolved. The patcher refuses an app whose
   own binaries have one unless asked to allow it (patcher/zircon, run_universal). Libraries that do not
   exist on the target iOS are weak-linked.
   1b. AsyncSequence / AsyncIteratorProtocol `Failure` witnesses (Swift 6, absent from the iOS 16 runtime)
   are marked with a record that says how to evaluate them, and the runtime lookups are routed to
   ZirconSwiftRuntimeCompat (plan_failure_witnesses, write_failure_witnesses).
3. SG_READ_ONLY is cleared on __DATA_CONST (the iOS 16 Objective-C runtime writes protocol references
   there while mapping an image).

Every change is checked afterwards: the bytes before __LINKEDIT may only differ where an edit was
intended, or the binary is refused. The caller re-signs the result.
"""
from __future__ import annotations

import bisect
import gzip
import json
import mmap
import os
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ENGINE_VERSION = 2   # 2: AsyncSequence Failure witnesses (step 1b)
PAGE = 0x4000
LC_SEGMENT_64, LC_SYMTAB, LC_DYSYMTAB = 0x19, 0x2, 0xB
LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB = 0xC, 0x80000018
LC_DYLD_INFO, LC_DYLD_INFO_ONLY, LC_DYLD_CHAINED_FIXUPS = 0x22, 0x80000022, 0x80000034
LINKEDIT_DATA = {0x1D, 0x1E, 0x26, 0x29, 0x2B, 0x2E, 0x80000033, 0x80000034, 0x36}
DYLIB_CMDS = {0xC, 0x80000018, 0x8000001F, 0x20, 0x80000023}
SG_READ_ONLY = 0x10
SYSTEM_PREFIXES = ("/System/", "/usr/lib/")
# Symbolic reference kinds the Swift demangler defines (context direct/indirect, accessor function,
# extended existential shapes, Objective-C protocol).
REF_KINDS = {0x01, 0x02, 0x09, 0x0A, 0x0B, 0x0C}
NAME_CHARS = set(b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_$")
METADATA_SECTIONS = {"__swift5_fieldmd", "__swift5_assocty", "__swift5_capture", "__swift5_builtin",
                     "__swift5_mpenum", "__constg_swiftt"}
DATA_SECTIONS = {"__const", "__data"}
CODE_SECTIONS = {"__text", "__stubs", "__auth_stubs", "__stub_helper", "__objc_stubs"}


class EngineError(Exception):
    pass


def log(debug, text):
    if debug:
        debug(text)


# ---- Mach-O ------------------------------------------------------------------------------------
class MachO:
    """A thin 64-bit Mach-O opened read-write through mmap (no full copy in memory)."""

    def __init__(self, path: Path, write: bool = True):
        self.path = path
        self.f = open(path, "r+b" if write else "rb")
        self.m = mmap.mmap(self.f.fileno(), 0, access=mmap.ACCESS_WRITE if write else mmap.ACCESS_READ)
        if struct.unpack_from("<I", self.m, 0)[0] != 0xFEEDFACF:
            self.close()
            raise EngineError("not a thin 64-bit Mach-O")
        self.parse()

    def close(self):
        try:
            self.m.flush()
            self.m.close()
        finally:
            self.f.close()

    def parse(self):
        m = self.m
        self._chained = False
        self.ncmds, self.sizeofcmds = struct.unpack_from("<II", m, 16)
        self.cmds, self.segments, self.sections, self.libs = [], [], [], []
        self.fixups = self.symtab = None
        self.cryptid = 0
        off = 32
        for _ in range(self.ncmds):
            cmd, size = struct.unpack_from("<II", m, off)
            self.cmds.append((off, cmd, size))
            if cmd == LC_SEGMENT_64:
                name = bytes(m[off + 8:off + 24]).rstrip(b"\0").decode()
                vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<4Q", m, off + 24)
                nsects, flags = struct.unpack_from("<II", m, off + 64)
                seg = {"name": name, "cmd": off, "vmaddr": vmaddr, "vmsize": vmsize, "fileoff": fileoff,
                       "filesize": filesize, "flags": flags, "index": len(self.segments), "sections": []}
                for k in range(nsects):
                    s = off + 72 + 80 * k
                    sec = {"name": bytes(m[s:s + 16]).rstrip(b"\0").decode(), "segment": name,
                           "addr": struct.unpack_from("<Q", m, s + 32)[0], "size": struct.unpack_from("<Q", m, s + 40)[0],
                           "offset": struct.unpack_from("<I", m, s + 48)[0],
                           "type": struct.unpack_from("<I", m, s + 64)[0] & 0xFF}
                    seg["sections"].append(sec)
                    self.sections.append(sec)
                self.segments.append(seg)
            elif cmd in DYLIB_CMDS:
                name_off = struct.unpack_from("<I", m, off + 8)[0]
                path = bytes(m[off + name_off:off + size]).split(b"\0", 1)[0].decode(errors="replace")
                self.libs.append({"cmd": off, "kind": cmd, "path": path})
            elif cmd == LC_DYLD_CHAINED_FIXUPS:
                self.fixups = struct.unpack_from("<II", m, off + 8)
            elif cmd == LC_SYMTAB:
                self.symtab = struct.unpack_from("<4I", m, off + 8)
            elif cmd in (0x21, 0x2C):
                self.cryptid = struct.unpack_from("<I", m, off + 16)[0]
            off += size
        self.cmds_end = off
        # The load command area ends where the first file data begins: a section's, or a later
        # segment's (a stub library's __TEXT may have no file-backed section at all).
        starts = [s["offset"] for s in self.sections if s["offset"] and s["size"] and s["type"] not in (1, 0xC, 0x12)]
        starts += [s["fileoff"] for s in self.segments if s["fileoff"] and s["filesize"]]
        self.first_section = min(starts) if starts else len(m)
        self.base = next((s["vmaddr"] for s in self.segments if s["name"] == "__TEXT"), 0)

    def segment(self, name):
        return next((s for s in self.segments if s["name"] == name), None)

    def section(self, seg, name):
        return next((s for s in self.sections if s["segment"] == seg and s["name"] == name), None)

    def off(self, va: int) -> int:
        for s in self.segments:
            if s["vmaddr"] <= va < s["vmaddr"] + s["filesize"]:
                return s["fileoff"] + va - s["vmaddr"]
        raise EngineError(f"address {va:#x} is not in the file")

    def va_of(self, off: int) -> int:
        for s in self.segments:
            if s["filesize"] and s["fileoff"] <= off < s["fileoff"] + s["filesize"]:
                return s["vmaddr"] + off - s["fileoff"]
        raise EngineError(f"file offset {off:#x} is in no segment")

    def i32(self, va):
        return struct.unpack_from("<i", self.m, self.off(va))[0]

    def u64(self, va):
        return struct.unpack_from("<Q", self.m, self.off(va))[0]

    def room(self) -> int:
        """Free bytes after the load commands, before the first section's data."""
        return self.first_section - self.cmds_end

    # -- chained fixups -------------------------------------------------------------------------
    def chained(self):
        """(header fields, import entries, per-segment starts) of LC_DYLD_CHAINED_FIXUPS, or None."""
        if self._chained is False:
            self._chained = self._read_chained()
        return self._chained

    def _read_chained(self):
        if not self.fixups:
            return None
        base = self.fixups[0]
        _v, starts, imp_off, sym_off, count, fmt, sym_fmt = struct.unpack_from("<7I", self.m, base)
        width = {1: 4, 2: 8, 3: 16}.get(fmt)
        if width is None or sym_fmt != 0:
            raise EngineError(f"unsupported chained import format {fmt}/{sym_fmt}")
        imports = []
        for i in range(count):
            e = base + imp_off + width * i
            if width == 16:
                w = struct.unpack_from("<Q", self.m, e)[0]
                ordinal, weak, name_off = w & 0xFFFF, (w >> 16) & 1, w >> 32
                if ordinal >= 0xFFF0:
                    ordinal -= 0x10000
            else:
                w = struct.unpack_from("<I", self.m, e)[0]
                ordinal, weak, name_off = w & 0xFF, (w >> 8) & 1, w >> 9
                if ordinal >= 0xF0:
                    ordinal -= 0x100
            s = base + sym_off + name_off
            name = bytes(self.m[s:self.m.find(b"\0", s)]).decode(errors="replace")
            imports.append({"entry": e, "width": width, "ordinal": ordinal, "weak": bool(weak), "name": name, "index": i})
        segs = {}
        p = base + starts
        seg_count = struct.unpack_from("<I", self.m, p)[0]
        for k in range(seg_count):
            so = struct.unpack_from("<I", self.m, p + 4 + 4 * k)[0]
            if so:
                q = p + so
                size, page_size, fmt_p, seg_off, _maxv, page_count = struct.unpack_from("<IHHQIH", self.m, q)
                pages = struct.unpack_from(f"<{page_count}H", self.m, q + 22)
                segs[k] = {"page_size": page_size, "format": fmt_p, "seg_off": seg_off, "pages": pages}
        return {"imports": imports, "segments": segs, "seg_count": seg_count, "starts": starts}

    def walk_fixups(self, chained):
        """Yield (file offset, raw 64-bit value, format) for every fixup location."""
        for k, s in chained["segments"].items():
            seg = self.segments[k]
            if s["format"] not in (2, 6):
                raise EngineError(f"pointer format {s['format']} is not supported")
            for i, start in enumerate(s["pages"]):
                if start == 0xFFFF:
                    continue
                off = seg["fileoff"] + i * s["page_size"] + start
                while True:
                    v = struct.unpack_from("<Q", self.m, off)[0]
                    yield off, v, s["format"]
                    nxt = (v >> 51) & 0xFFF
                    if not nxt:
                        break
                    off += 4 * nxt

    def rebase_target(self, v: int, fmt: int) -> int:
        t = (v & 0xFFFFFFFFF) | (((v >> 36) & 0xFF) << 56)
        return t + self.base if fmt == 6 else t

    def fixup_format(self, va: int) -> int:
        c = self.chained()
        for k, s in (c["segments"] if c else {}).items():
            seg = self.segments[k]
            if seg["vmaddr"] <= va < seg["vmaddr"] + seg["vmsize"]:
                return s["format"]
        return 6


# ---- target iOS symbols ----------------------------------------------------------------------
class OSSymbols:
    """What the target iOS exports, from a Zircon OS database, optionally confirmed on the running
    iPhone (dlopen/dlsym in a child process, so a library that misbehaves cannot stop the patcher)."""

    def __init__(self, db: Path, wanted: set[str], live: bool = False, debug=None):
        self.libs, self.absent, self.reexports, self.owners, self.present = [], set(), {}, {}, set()
        with gzip.open(db, "rt", encoding="utf-8") as f:
            head = f.readline().split()
            if head[:2] != ["zircon-os-db", "1"]:
                raise EngineError(f"{db.name} is not a Zircon OS database")
            self.os = head[2]
            for line in f:
                kind = line[0]
                if kind == "S":
                    name, _, idx = line[2:].rstrip("\n").rpartition(" ")
                    if name in wanted:
                        self.owners[name] = [self.libs[int(i)] for i in idx.split(",")]
                elif kind == "L":
                    self.libs.append(line[2:].rstrip("\n"))
                elif kind == "A":
                    self.absent.add(line[2:].rstrip("\n"))
                elif kind == "P":
                    self.present.add(line[2:].rstrip("\n"))
                elif kind == "R":
                    a, b = line[2:].rstrip("\n").split(" ", 1)
                    self.reexports.setdefault(a, []).append(b)
        self.known = set(self.libs)
        self.present |= self.known
        self.live_present: set[tuple[str, str]] = set()
        self.live_libs: set[str] = set()
        self.live = live
        self.debug = debug

    def _closure(self, lib, seen=None):
        seen = seen if seen is not None else set()
        if lib in seen:
            return seen
        seen.add(lib)
        for r in self.reexports.get(lib, ()):
            self._closure(r, seen)
        return seen

    def exists(self, lib: str) -> bool:
        """Whether the system library `lib` exists on the target iOS."""
        if lib in self.live_libs:
            return True
        return lib not in self.absent and (lib in self.present or not lib.startswith(SYSTEM_PREFIXES))

    def provides(self, lib: str, name: str) -> bool | None:
        """True/False when the target iOS does/doesn't export `name` through `lib`; None when Zircon has
        no data for `lib` (left as it is)."""
        if not self.exists(lib):
            return False
        if (lib, name) in self.live_present:
            return True
        if lib not in self.known:
            return None
        return bool(self._closure(lib) & set(self.owners.get(name, ())))

    def other_owners(self, lib: str, name: str) -> list[str]:
        return sorted(o for o in self.owners.get(name, ()) if o != lib and self.exists(o))

    def confirm_live_libs(self, libs: list[str]) -> None:
        """On an iPhone: which of `libs` (absent per the database) exist on the running system."""
        if not self.live or not libs:
            return
        code = ("import ctypes,json,sys\n"
                "d=ctypes.CDLL(None);d.dlopen_preflight.restype=ctypes.c_bool;d.dlopen_preflight.argtypes=[ctypes.c_char_p]\n"
                "print(json.dumps([l for l in json.load(sys.stdin) if d.dlopen_preflight(l.encode())]))\n")
        try:
            r = subprocess.run([sys.executable, "-c", code], input=json.dumps(libs), capture_output=True, text=True, timeout=120)
            found = json.loads(r.stdout or "[]") if r.returncode == 0 else []
        except (OSError, ValueError, subprocess.TimeoutExpired):
            found = []
        self.live_libs |= set(found)
        log(self.debug, f"engine: running iOS has {len(found)} of {len(libs)} libraries the database lacks")

    def confirm_live(self, pairs: list[tuple[str, str]]) -> None:
        """On an iPhone: ask the running system about imports the database says are missing (the device
        may run a newer iOS than the database, which then has them)."""
        if not self.live or not pairs:
            return
        code = ("import ctypes,json,sys\n"
                "d=ctypes.CDLL(None);d.dlopen.restype=ctypes.c_void_p;d.dlopen.argtypes=[ctypes.c_char_p,ctypes.c_int]\n"
                "d.dlsym.restype=ctypes.c_void_p;d.dlsym.argtypes=[ctypes.c_void_p,ctypes.c_char_p]\n"
                "h={};out=[]\n"
                "for lib,name in json.load(sys.stdin):\n"
                " if lib not in h: h[lib]=d.dlopen(lib.encode(),1)\n"
                " if h[lib] and d.dlsym(h[lib],(name[1:] if name.startswith('_') else name).encode()): out.append([lib,name])\n"
                "print(json.dumps(out))\n")
        try:
            r = subprocess.run([sys.executable, "-c", code], input=json.dumps(pairs), capture_output=True,
                               text=True, timeout=300)
            found = json.loads(r.stdout or "[]") if r.returncode == 0 else []
        except (OSError, ValueError, subprocess.TimeoutExpired):
            found = []
        self.live_present |= {tuple(x) for x in found}
        log(self.debug, f"engine: running iOS has {len(found)} of {len(pairs)} imports the database lacks")


def running_ios() -> str | None:
    """The iOS version of the running device, or None when not on iOS."""
    if sys.platform != "darwin" or not os.uname().machine.startswith(("iPhone", "iPad", "iPod")):
        return None
    try:
        import ctypes
        libc = ctypes.CDLL(None)
        size = ctypes.c_size_t(64)
        buf = ctypes.create_string_buffer(64)
        if libc.sysctlbyname(b"kern.osproductversion", buf, ctypes.byref(size), None, 0) == 0:
            return buf.value.decode()
    except (OSError, AttributeError):
        pass
    return None


# ---- 1. Objective-C protocol references in Swift type names ----------------------------------
def _parse_name(m: MachO, start: int, end: int):
    """(length, items, reference positions) of the NUL-terminated mangled name at `start`, or None."""
    o = m.off(start)
    i, items, refs = 0, [], set()
    buf = m.m
    while start + i < end:
        c = buf[o + i]
        if c == 0:
            return i, items, refs
        if c in REF_KINDS:
            rel = struct.unpack_from("<i", buf, o + i + 1)[0]
            refs.add(start + i)
            items.append(("ref", c, start + i + 1 + rel))
            i += 5
        elif c == 0xFF or c in NAME_CHARS:
            items.append(("b", bytes([c])))
            i += 1
        else:
            return None
    return None


def _objc_positions(m: MachO, typeref, protorefs) -> list[int]:
    va, size = typeref["addr"], typeref["size"]
    o = m.off(va)
    data = m.m[o:o + size]
    plo, pend = protorefs["addr"], protorefs["addr"] + protorefs["size"]
    out, i = [], data.find(b"\x0c")
    while i != -1 and i + 5 <= len(data):
        t = va + i + 1 + struct.unpack_from("<i", data, i + 1)[0]
        try:
            if t % 4 == 0:
                slot = t + m.i32(t)
                if plo <= slot < pend and (slot - plo) % 8 == 0:
                    out.append(va + i)
        except (EngineError, struct.error):
            pass
        i = data.find(b"\x0c", i + 1)
    return out


class NameRefs:
    """32-bit relative pointers to names in [lo, hi), by record layout (see module docstring)."""

    def __init__(self, m: MachO, lo: int, hi: int):
        self.m, self.lo, self.hi = m, lo, hi
        self.meta: dict[int, list[int]] = {}
        self.data: dict[int, list[tuple[int, int]]] = {}
        self.data_words: set[int] = set()
        cs = m.section("__TEXT", "__cstring")
        self.cstring = (cs["addr"], cs["addr"] + cs["size"]) if cs else (0, 0)
        self.writable = [(s["vmaddr"], s["vmaddr"] + s["vmsize"]) for s in m.segments if s["name"].startswith(("__DATA", "__AUTH"))]
        for s in m.sections:
            if s["name"] in CODE_SECTIONS or not s["offset"] or not (s["name"] in METADATA_SECTIONS or s["name"] in DATA_SECTIONS):
                continue
            first = (s["addr"] + 3) & ~3
            n = (s["addr"] + s["size"] - first) // 4
            if n <= 0:
                continue
            o = s["offset"] + (first - s["addr"])
            view = memoryview(m.m)
            words = view[o:o + 4 * n].cast("i")
            meta = s["name"] in METADATA_SECTIONS
            for k in range(n):
                t = first + 4 * k + words[k]
                if lo <= t < hi:
                    if meta:
                        self.meta.setdefault(t, []).append(first + 4 * k)
                    else:
                        nxt = words[k + 1] if k + 1 < n else 0
                        self.data.setdefault(t, []).append((first + 4 * k, nxt))
                        self.data_words.add(first + 4 * k)
            words.release()
            view.release()
        self.tagged = self._keypath_refs()
        # Absolute pointers (chained-fixup rebases) to a name: witness tables tag associated-type
        # names with bit 0, so an odd target is name + 1. write_names redirects these itself.
        self.rebased: set[int] = set()
        chained = m.chained()
        if chained:
            for _off, v, fmt in m.walk_fixups(chained):
                if not v >> 63:
                    t = m.rebase_target(v, fmt)
                    t -= t & 1
                    if lo <= t < hi:
                        self.rebased.add(t)
        self.starts = sorted(set(self.meta) | set(self.data) | set(self.tagged) | self.rebased)

    def _target(self, va):
        try:
            return va + self.m.i32(va)
        except (EngineError, struct.error):
            return None

    def _word(self, va):
        try:
            return self.m.i32(va)
        except (EngineError, struct.error):
            return None

    def _keypath_refs(self) -> dict[int, list[int]]:
        """Type references inside key path patterns: name start -> the words that point at it.

        A pattern (swift/stdlib/public/core/KeyPath.swift, _walkKeyPathPattern) is {once cache
        (rel: 0 or __DATA), generic environment, root type, leaf type, KVC string (rel: 0 or
        __cstring), buffer header (u32, size in the low 24 bits), components}. Type references are
        relative pointers to a mangled name + 1 (bit 0 means "mangled name", see
        _resolveKeyPathGenericArgReference): the root, the leaf, the type between two components and
        an external component's generic arguments. Candidates are odd words that land one byte into a
        name; a pattern counts only if its header checks out and its components walk to exactly the
        buffer's end, and then only those type reference words are taken."""
        lo, hi = self.lo, self.hi
        out: dict[int, list[int]] = {}
        seen: set[int] = set()
        for t, srcs in self.data.items():
            if not t & 1 or not lo < t <= hi:
                continue
            for src, _nxt in srcs:
                for p in (src - 8, src - 12):              # src is the root or the leaf
                    if p in seen or p % 4:
                        continue
                    refs = self._pattern_refs(p)
                    if refs is None:
                        continue
                    seen.add(p)
                    for q in refs:
                        w = self._word(q)
                        r = q + w if w is not None else 0
                        if r & 1 and lo < r <= hi:
                            out.setdefault(r - 1, []).append(q)
        return out

    def _pattern_refs(self, p: int):
        """The type reference words of the key path pattern at `p`, or None if it is not one."""
        once, _env, root, leaf, kvc, header = (self._word(p + 4 * i) for i in range(6))
        if None in (once, root, leaf, kvc, header):
            return None
        if not (p + 8 + root) & 1 or not (p + 12 + leaf) & 1:
            return None
        if once and not any(a <= p + once < b for a, b in self.writable):
            return None
        if kvc and not self.cstring[0] <= p + 16 + kvc < self.cstring[1]:
            return None
        header &= 0xFFFFFFFF
        size = header & 0xFFFFFF
        if header & 0x3F000000 or size % 4 or size > 0x10000:
            return None
        refs, q, end = [p + 8, p + 12], p + 24, p + 24 + size
        while q < end:
            h = self._word(q)
            if h is None:
                return None
            q += 4
            disc, payload = (h >> 24) & 0x7F, h & 0xFFFFFF
            if disc == 0:                                  # external: descriptor, generic args, local candidate
                refs += [q + 4 + 4 * i for i in range(payload)]
                q += 4 * (1 + payload)
                local = self._word(q)
                if local is None:
                    return None
                q += 4 + self._component_body(local)
            elif disc in (1, 2, 3):
                q += self._component_body(h)
            elif disc != 4 or payload > 2:                 # 4: optional chain / wrap / force
                return None
            if q >= end:
                break
            refs.append(q)                                 # the type between this component and the next
            q += 4
        return refs if q == end else None

    @staticmethod
    def _component_body(h: int) -> int:
        disc = (h >> 24) & 0x7F
        if disc in (1, 3):                                 # struct / class stored property
            return 4 if h & 0x7FFFFF >= 0x7FFFFD else 0
        if disc == 2:                                      # computed: id, getter, [setter], [arguments]
            return 8 + (4 if h & 0x400000 else 0) + (12 if h & 0x80000 else 0)
        return 0

    def sources(self, start: int, length: int) -> list[tuple[int, str]]:
        """(word, kind): "rel" a relative pointer, "len" one followed by the name's length, "tag" a
        relative pointer to name + 1, "abs" a rebase (written by write_names from the fixups)."""
        out = [(s, "rel") for s in self.meta.get(start, ())]
        out += [(s, "len") for s, nxt in self.data.get(start, ()) if nxt in (length, -length)]
        out += [(s, "tag") for s in self.tagged.get(start, ())]
        if start in self.rebased:
            out.append((start, "abs"))
        return out


def _protocol_text(m: MachO, record: int, protorefs) -> bytes:
    slot = record + m.i32(record)
    if not protorefs["addr"] <= slot < protorefs["addr"] + protorefs["size"]:
        raise EngineError(f"record {record:#x} does not point into __objc_protorefs")
    fmt = m.fixup_format(slot)
    v = m.u64(slot)
    if v >> 63:
        raise EngineError("protocol reference is bound, not rebased")
    proto = m.rebase_target(v, fmt)
    nv = m.u64(proto + 8)
    o = m.off(m.rebase_target(nv, m.fixup_format(proto + 8)))
    name = bytes(m.m[o:m.m.find(b"\0", o)]).decode()
    if name.startswith("_TtP") and name.endswith("_"):
        return (name[4:-1] + "P").encode()
    if not name.isidentifier():
        raise EngineError(f"unexpected protocol name {name!r}")
    return f"So{len(name)}{name}P".encode()


def plan_names(m: MachO, debug=None) -> dict | None:
    """The type-name rewrite this binary needs, or None when it holds no 0x0c reference."""
    typeref = m.section("__TEXT", "__swift5_typeref")
    protorefs = m.section("__DATA_CONST", "__objc_protorefs") or m.section("__DATA", "__objc_protorefs")
    if not typeref or not protorefs:
        return None
    positions = _objc_positions(m, typeref, protorefs)
    if not positions:
        return None
    end = typeref["addr"] + typeref["size"]
    refs = NameRefs(m, typeref["addr"], end)
    names, unreferenced = {}, []
    for p in positions:
        i = bisect.bisect_right(refs.starts, p)
        found = False
        for s0 in reversed(refs.starts[max(0, i - 256):i]):
            if s0 in names:
                found |= p in names[s0]["positions"]
                continue
            parsed = _parse_name(m, s0, end)
            if not parsed or p not in parsed[2]:
                continue
            src = refs.sources(s0, parsed[0])
            if src:
                names[s0] = {"length": parsed[0], "items": parsed[1], "sources": src, "positions": parsed[2]}
                found = True
        if not found:
            unreferenced.append(p)
    for start, n in names.items():
        new, swift_seen = [], False
        for it in n["items"]:
            if it[0] == "ref" and it[1] == 0x0C:
                text = _protocol_text(m, it[2], protorefs)
                swift_seen |= not text.startswith(b"So")
                new.append(("b", text))
            else:
                if swift_seen and it[0] == "b" and it[1] == b"A":
                    raise EngineError(f"back-reference after a Swift @objc protocol in the name at {start:#x}")
                new.append(it)
        n["new"] = new
        n["new_len"] = sum(len(it[1]) if it[0] == "b" else 5 for it in new)
    need = sum(n["new_len"] + 2 for n in names.values())
    log(debug, f"engine: {len(positions)} protocol references in {len(names)} names; {len(unreferenced)} not referenced; {need} bytes")
    return {"names": names, "need": need, "unreferenced": unreferenced, "positions": len(positions)}


def parameter_pack_types(m: MachO) -> list[str]:
    """Names of the generic types this binary defines with a parameter pack (`each T`). Their
    metadata needs the Swift 5.9 runtime (iOS 17): an older swift_getGenericMetadata reads the pack's
    element count as a type and crashes, and no import can be pointed elsewhere to avoid it."""
    sec = m.section("__TEXT", "__swift5_types")
    out = []
    if not sec:
        return out
    for i in range(sec["size"] // 4):
        at = sec["addr"] + 4 * i
        try:
            v = m.i32(at)
            if v & 3:                                  # only direct type descriptors
                continue
            d = at + (v & ~3)
            flags = m.i32(d) & 0xFFFFFFFF
            kind = flags & 0x1F
            if not flags & 0x80 or kind not in (16, 17, 18):      # generic class / struct / enum
                continue
            g = d + (44 if kind == 16 else 28) + 8     # descriptor, then instantiation cache and pattern
            nparams, _nreq, _nkey, gflags = struct.unpack_from("<4H", m.m, m.off(g))
            o = m.off(g + 8)
            if gflags & 1 or any(k & 0x3F == 1 for k in m.m[o:o + nparams]):
                n = m.off(d + 8 + m.i32(d + 8))
                out.append(bytes(m.m[n:m.m.find(b"\0", n)]).decode(errors="replace"))
        except (EngineError, struct.error):
            continue
    return list(dict.fromkeys(out))


# ---- 1b. Swift 6 `Failure` of AsyncSequence / AsyncIteratorProtocol ------------------------------
# iOS 18 added an associated type Failure to both protocols. On an older runtime its descriptor must
# bind to NULL (a non-NULL descriptor outside the protocol's requirements is fatal when the runtime
# builds a witness table), so the conformance's Failure witness is skipped there, and code that asks
# for Failure gets an answer only through ZirconSwiftRuntimeCompat (Sources/assoc_failure.c). That
# needs to know which resilient witness is the Failure one, which its NULL requirement no longer says:
# each such witness is pointed at a "ZRFAILW1" record (FAILURE_RECORD bytes) that keeps the original
# mangled name, classified here.
CONCURRENCY = "/usr/lib/swift/libswift_Concurrency.dylib"
FAILURE_ASSOC = {"_$s7FailureSciTl": 0, "_$s7FailureScITl": 1}     # 0 AsyncSequence, 1 AsyncIteratorProtocol
FAILURE_PROTOCOLS = {"_$sSciMp", "_$sScIMp"}
FAILURE_IMPORTS = set(FAILURE_ASSOC) | {"_$sScI7FailureScI_s5ErrorTn"}
FAILURE_ROUTED = {"_swift_getAssociatedTypeWitness", "_swift_getAssociatedConformanceWitness"}
FAILURE_MAGIC = b"ZRFAILW1"
FAILURE_RECORD = 24
W_NAME, W_PARAM, W_UNSUPPORTED = 1, 2, 3


def _u32(m: MachO, va: int) -> int:
    return struct.unpack_from("<I", m.m, m.off(va))[0]


def binds(m: MachO) -> dict[int, str]:
    """Address -> imported symbol name of every chained-fixup bind."""
    c = m.chained()
    out = {}
    if c:
        for off, v, _fmt in m.walk_fixups(c):
            if v >> 63:
                out[m.va_of(off)] = c["imports"][v & 0xFFFFFF]["name"]
    return out


def imports_failure(m: MachO) -> bool:
    c = m.chained()
    return bool(c) and any(i["name"] in FAILURE_IMPORTS for i in c["imports"])


def _failure_param(plain: bytes) -> tuple[int, int] | None:
    """(flat index n, protocol) when the name is exactly `τ_0_n.Failure`, the Failure of τ_0_n's
    conformance to AsyncSequence (0, `Sci`) or AsyncIteratorProtocol (1, `ScI`)."""
    for proto, mangled in ((0, b"Sci"), (1, b"ScI")):
        head = b"7Failure" + mangled + b"Q"
        if not plain.startswith(head):
            continue
        rest = plain[len(head):]
        if rest in (b"z", b"yz"):
            return 0, proto
        if rest == b"y_":
            return 1, proto
        mid = rest[1:-1]
        if rest[:1] == b"y" and rest[-1:] == b"_" and mid.isdigit() and (mid == b"0" or mid[:1] != b"0"):
            return int(mid) + 2, proto                 # INDEX ::= NATURAL '_' is N + 1, after 'y' one more
    return None


def _classify_failure(m: MachO, name: int) -> dict:
    seg = next((s for s in m.segments if s["vmaddr"] <= name < s["vmaddr"] + s["vmsize"]), None)
    parsed = _parse_name(m, name, seg["vmaddr"] + seg["filesize"]) if seg else None
    if parsed is None:
        return {"kind": W_UNSUPPORTED, "name": name, "length": 0, "param": 0, "text": "?"}
    length, items, _refs = parsed
    plain = b"".join(it[1] if it[0] == "b" else b"\x01" for it in items)
    text = plain.decode("latin-1").replace("\x01", "<ref>")
    param = _failure_param(plain)
    if param is not None:
        # The record's protocol is the one whose Failure the name takes: τ_0_n's, not the conformance's
        # (an iterator's Failure is often its base sequence's).
        return {"kind": W_PARAM, "name": name, "length": length, "param": param[0], "param_protocol": param[1],
                "text": text}
    if plain[:1] == b"\xff" or re.search(rb"7Failure(Sci|ScI)?Q", plain):
        # Relative to the protocol, or a Failure member inside a larger type: the iOS 16 demangler
        # cannot evaluate it and the runtime part does not either.
        return {"kind": W_UNSUPPORTED, "name": name, "length": length, "param": 0, "text": text}
    return {"kind": W_NAME, "name": name, "length": length, "param": 0, "text": text}


def plan_failure_witnesses(m: MachO) -> list[dict]:
    """The Failure witnesses of this binary's AsyncSequence and AsyncIteratorProtocol conformances that
    are not yet marked: [{entry, conformance, protocol, kind, name, length, param, text}]."""
    if not imports_failure(m):
        return []
    sec = m.section("__TEXT", "__swift5_proto")
    if not sec:
        return []
    bound = binds(m)

    def indirect(va):
        r = m.i32(va)
        return bound.get(va + (r & ~1)) if r & 1 else None

    out = []
    for i in range(sec["size"] // 4):
        rec = sec["addr"] + 4 * i
        d = rec + m.i32(rec)
        if indirect(d) not in FAILURE_PROTOCOLS:
            continue
        flags = _u32(m, d + 12)
        if not flags & 0x10000:                        # no resilient witnesses
            continue
        q = d + 16 + (4 if flags & 0x40 else 0) + 12 * ((flags >> 8) & 0xFF) + 8 * ((flags >> 24) & 0xFF)
        for j in range(_u32(m, q)):
            e = q + 4 + 8 * j
            proto = FAILURE_ASSOC.get(indirect(e))
            if proto is None:
                continue
            w = e + 4 + m.i32(e + 4)
            if not w & 3 and bytes(m.m[m.off(w):m.off(w) + 8]) == FAILURE_MAGIC:
                continue                               # already marked
            c = _classify_failure(m, w & ~1)
            c["protocol"] = c.pop("param_protocol", proto)
            out.append({"entry": e, "conformance": d, **c})
    return out


def write_failure_witnesses(m: MachO, plan: list[dict], lo: int, hi: int) -> list[tuple[int, int]]:
    """Write a record for every planned witness after the last used byte of [lo, hi) and point the
    witness at it; returns the changed (va, size) ranges."""
    if not plan:
        return []
    o_lo = m.off(lo)
    used = len(bytes(m.m[o_lo:o_lo + (hi - lo)]).rstrip(b"\0"))
    at = (lo + used + 1 + 7) & ~7                      # +1 keeps the NUL of a name written before
    size = FAILURE_RECORD * len(plan)
    if at + size > hi:
        raise EngineError("not enough space for the Failure witness records")
    if any(m.m[m.off(at):m.off(at) + size]):
        raise EngineError("the space for the Failure witness records is not empty")
    changed = [(at, size)]
    for k, w in enumerate(plan):
        rec = at + FAILURE_RECORD * k
        field = rec + 16
        m.m[m.off(rec):m.off(rec) + FAILURE_RECORD] = FAILURE_MAGIC + struct.pack(
            "<BBBBHHiI", w["kind"], w["protocol"], 0, 0, w["param"], 0, w["name"] - field, w["length"])
        struct.pack_into("<i", m.m, m.off(w["entry"] + 4), rec - (w["entry"] + 4))
        changed.append((w["entry"] + 4, 4))
    return changed


def text_padding(m: MachO) -> tuple[int, int]:
    text = m.segment("__TEXT")
    used = max(s["addr"] + s["size"] for s in text["sections"])
    return (used + 3) & ~3, text["vmaddr"] + text["filesize"]


def write_names(m: MachO, plan: dict, at: int, limit: int) -> list[tuple[int, int]]:
    """Write the rewritten names from `at`, redirect their references; returns the changed (va, size) ranges."""
    placed, cur = {}, at
    for old in sorted(plan["names"]):
        n = plan["names"][old]
        cur = (cur + 1) & ~1                       # witness tables tag associated-type names with bit 0
        pos, out = cur, bytearray()
        for it in n["new"]:
            if it[0] == "b":
                out += it[1]
            else:
                field = pos + len(out) + 1
                out += bytes([it[1]]) + struct.pack("<i", it[2] - field)
        out += b"\0"
        if pos + len(out) > limit:
            raise EngineError("not enough space for the rewritten names")
        o = m.off(pos)
        if any(m.m[o:o + len(out)]):
            raise EngineError("the space for the rewritten names is not empty")
        m.m[o:o + len(out)] = bytes(out)
        placed[old] = n["placed"] = pos
        cur += len(out)
    changed = [(at, cur - at)]
    for old, new in placed.items():
        n = plan["names"][old]
        for src, kind in n["sources"]:
            if kind == "abs":
                continue
            o = m.off(src)
            struct.pack_into("<i", m.m, o, new + (kind == "tag") - src)
            if kind == "len":
                nxt = struct.unpack_from("<i", m.m, o + 4)[0]
                struct.pack_into("<i", m.m, o + 4, n["new_len"] if nxt > 0 else -n["new_len"])
            changed.append((src, 8 if kind == "len" else 4))
    # Absolute pointers to a name (witness tables, tagged +1) are chained-fixup rebases.
    chained = m.chained()
    if chained:
        olds = set(placed)
        for off, v, fmt in m.walk_fixups(chained):
            if v >> 63:
                continue
            t = m.rebase_target(v, fmt)
            tag = 0 if t in olds else 1 if t - 1 in olds else None
            if tag is None:
                continue
            new_t = placed[t - tag] + tag
            enc = new_t - m.base if fmt == 6 else new_t
            struct.pack_into("<Q", m.m, off, (v & ~0xFFFFFFFFF) | enc)
            seg = next(s for s in m.segments if s["fileoff"] <= off < s["fileoff"] + s["filesize"])
            changed.append((seg["vmaddr"] + off - seg["fileoff"], 8))
    return changed


# ---- growing a binary: a segment before __LINKEDIT -----------------------------------------
def insert_segment(src: Path, dst: Path, name: str, size: int, debug=None) -> int:
    """Write `src` to `dst` with an empty read-only segment `name` of `size` bytes (a page multiple)
    inserted before __LINKEDIT. Returns its vmaddr. Everything before __LINKEDIT keeps its address."""
    m = MachO(src, write=False)
    try:
        le = m.segment("__LINKEDIT")
        if not le or m.segments[-1] is not le:
            raise EngineError("__LINKEDIT is not the last segment")
        if m.room() < 72 or any(m.m[m.cmds_end:m.cmds_end + 72]):
            raise EngineError("no room for another load command")
        k = le["index"]
        new_va, new_off = le["vmaddr"], le["fileoff"]
        if new_off % PAGE or new_va % PAGE:
            raise EngineError("__LINKEDIT is not page aligned")
        linkedit = bytearray(m.m[le["fileoff"]:le["fileoff"] + le["filesize"]])
        grow, at = 0, None                         # bytes added inside __LINKEDIT, and where
        chained = m.chained()
        if chained:
            fx_off, fx_size = m.fixups
            rel = fx_off - le["fileoff"]
            st = rel + chained["starts"]
            seg_count = chained["seg_count"]
            if seg_count != len(m.segments):
                raise EngineError("unexpected chained fixups segment count")
            # One more starts entry (for the new segment, before __LINKEDIT's) plus 4 bytes of
            # padding keeps 8-byte alignment; offsets past the array move by 8.
            entries = list(struct.unpack_from(f"<{seg_count}I", linkedit, st + 4))
            entries = [e + 8 if e else 0 for e in entries]
            entries.insert(k, 0)
            array_end = st + 4 + 4 * seg_count
            linkedit[array_end:array_end] = b"\0" * 8
            struct.pack_into(f"<I{seg_count + 1}I", linkedit, st, seg_count + 1, *entries)
            hdr = list(struct.unpack_from("<7I", linkedit, rel))
            for i in (2, 3):                       # imports_offset, symbols_offset
                if hdr[i] > chained["starts"]:
                    hdr[i] += 8
            struct.pack_into("<7I", linkedit, rel, *hdr)
            grow, at = 8, fx_off
        # Load commands: shift every __LINKEDIT offset; insert the new LC_SEGMENT_64 before __LINKEDIT's.
        head = bytearray(m.m[0:m.first_section])
        ncmds, sizeofcmds = struct.unpack_from("<II", head, 16)

        def moved(o):
            if not o:
                return o
            o += size
            return o + grow if at is not None and o > at + size else o
        for off, cmd, csize in m.cmds:
            if cmd == LC_SYMTAB:
                symoff, nsyms, stroff, strsize = struct.unpack_from("<4I", head, off + 8)
                struct.pack_into("<4I", head, off + 8, moved(symoff), nsyms, moved(stroff), strsize)
            elif cmd == LC_DYSYMTAB:
                for field in (32, 40, 48, 56, 64, 72):   # tocoff, modtaboff, extrefsymoff, indirectsymoff, extreloff, locreloff
                    v = struct.unpack_from("<I", head, off + field)[0]
                    struct.pack_into("<I", head, off + field, moved(v))
            elif cmd in LINKEDIT_DATA:
                dataoff, datasize = struct.unpack_from("<II", head, off + 8)
                if cmd == LC_DYLD_CHAINED_FIXUPS:
                    datasize += grow
                    struct.pack_into("<II", head, off + 8, dataoff + size, datasize)
                else:
                    struct.pack_into("<II", head, off + 8, moved(dataoff), datasize)
            elif cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
                for field in (8, 16, 24, 32, 40):
                    v = struct.unpack_from("<I", head, off + field)[0]
                    struct.pack_into("<I", head, off + field, moved(v))
        new_le_size = le["filesize"] + grow
        struct.pack_into("<4Q", head, le["cmd"] + 24, new_va + size, (new_le_size + PAGE - 1) & ~(PAGE - 1),
                         new_off + size, new_le_size)
        seg_cmd = struct.pack("<II16s4Q4I", LC_SEGMENT_64, 72, name.encode(), new_va, size, new_off, size, 1, 1, 0, 0)
        head[le["cmd"]:le["cmd"]] = seg_cmd
        del head[m.first_section:]
        struct.pack_into("<II", head, 16, ncmds + 1, sizeofcmds + 72)
        with open(dst, "wb") as out:
            out.write(head)
            pos = m.first_section
            while pos < new_off:
                n = min(1 << 24, new_off - pos)
                out.write(m.m[pos:pos + n])
                pos += n
            out.write(b"\0" * size)
            out.write(linkedit)
        log(debug, f"engine: added segment {name} at {new_va:#x} ({size} bytes)")
        return new_va
    finally:
        m.close()


# ---- 2. imports ----------------------------------------------------------------------------------
def _uleb(buf, o):
    v = shift = 0
    while True:
        b = buf[o]
        o += 1
        v |= (b & 0x7F) << shift
        shift += 7
        if b < 0x80:
            return v, o


def export_trie(m: MachO):
    """(file offset, size) of the export trie, or None."""
    for off, cmd, _size in m.cmds:
        if cmd == 0x80000033:                      # LC_DYLD_EXPORTS_TRIE
            o, n = struct.unpack_from("<II", m.m, off + 8)
            return (o, n) if n else None
        if cmd in (LC_DYLD_INFO, LC_DYLD_INFO_ONLY):
            o, n = struct.unpack_from("<II", m.m, off + 40)
            return (o, n) if n else None
    return None


def reexports(m: MachO) -> list[dict]:
    """Symbols this binary re-exports from another library (EXPORT_SYMBOL_FLAGS_REEXPORT): where the
    library ordinal is stored, the ordinal, the exported name and the name in that library."""
    trie = export_trie(m)
    if not trie:
        return []
    base, size = trie
    buf, out, todo, seen = m.m, [], [(0, b"")], set()
    while todo:
        node, prefix = todo.pop()
        if node in seen or node >= size:
            continue
        seen.add(node)
        o = base + node
        term, o = _uleb(buf, o)
        nxt = o + term
        if term:
            flags, q = _uleb(buf, o)
            if flags & 0x08:
                at = q
                ordinal, q = _uleb(buf, q)
                end = buf.find(b"\0", q)
                imported = bytes(buf[q:end]) or prefix
                out.append({"at": at, "width": q - at, "ordinal": ordinal, "name": prefix.decode(errors="replace"),
                            "imported": imported.decode(errors="replace")})
        o = nxt
        count = buf[o]
        o += 1
        for _ in range(count):
            end = buf.find(b"\0", o)
            edge = bytes(buf[o:end])
            child, o = _uleb(buf, end + 1)
            todo.append((child, prefix + edge))
    return out


def install_name(m: MachO) -> str | None:
    for off, cmd, size in m.cmds:
        if cmd == 0xD:                             # LC_ID_DYLIB
            name_off = struct.unpack_from("<I", m.m, off + 8)[0]
            return bytes(m.m[off + name_off:off + size]).split(b"\0", 1)[0].decode(errors="replace")
    return None


def reexport_gaps(paths: list[Path], osdb: OSSymbols, frameworks, replace: set[str]) -> dict[str, set[str]]:
    """For the app's own libraries: install name -> symbols they re-export from the system that the
    target iOS lacks and nothing provides. An import of one of those through that library is then
    handled like an import of the system library itself (see plan_imports)."""
    out = {}
    for p in paths:
        try:
            m = MachO(p, write=False)
        except (EngineError, OSError, ValueError):
            continue
        try:
            name = install_name(m)
            if name:
                gaps = {n for _l, n in plan_imports(m, osdb, frameworks, replace)["reexport_unresolved"]}
                if gaps:
                    out[name] = gaps
        finally:
            m.close()
    return out


def plan_imports(m: MachO, osdb: OSSymbols, frameworks: list[tuple[str, str | None, set[str]]],
                 replace: set[str], app_gaps: dict[str, set[str]] | None = None) -> dict:
    """Decide what happens to every import. frameworks: (name, system library it stands in for or None
    for any, exported symbols). app_gaps: from reexport_gaps."""
    chained = m.chained()
    libs = [l["path"] for l in m.libs]
    retarget, weak, unresolved, kept = [], [], [], 0
    absent_libs = sorted({l for l in libs if l.startswith(SYSTEM_PREFIXES) and not osdb.exists(l)})
    app_gaps = app_gaps or {}
    for imp in (chained["imports"] if chained else []):
        if not 0 < imp["ordinal"] <= len(libs):
            continue
        lib = libs[imp["ordinal"] - 1]
        name = imp["name"]
        if name in app_gaps.get(lib, ()):
            # The app's own library passes this system symbol through, and the target lacks it.
            fw = next((f for f, _flib, syms in frameworks if name in syms), None)
            others = osdb.other_owners(lib, name)
            if fw:
                retarget.append((imp, f"@rpath/{fw}.framework/{fw}", fw))
            elif len(others) == 1:
                retarget.append((imp, others[0], None))
            else:
                if not imp["weak"]:
                    unresolved.append((lib, name))
                weak.append(imp)
            continue
        if not lib.startswith(SYSTEM_PREFIXES):
            continue
        has = osdb.provides(lib, name)
        if has is None:
            continue
        fw = next((f for f, flib, syms in frameworks if name in syms and (flib is None or flib == lib)), None)
        if has and not (name in replace and fw):
            kept += 1
            continue
        if has and fw:
            retarget.append((imp, f"@rpath/{fw}.framework/{fw}", fw))
            continue
        others = osdb.other_owners(lib, name)
        if len(others) == 1:
            retarget.append((imp, others[0], None))
        elif fw:
            retarget.append((imp, f"@rpath/{fw}.framework/{fw}", fw))
        elif imp["weak"]:
            weak.append(imp)                    # already weak: binds to NULL on the target iOS
        else:
            unresolved.append((lib, name))
            weak.append(imp)
    # Re-exported symbols (the export trie names a library ordinal): an app framework may pass a system
    # symbol through to the app, so the app's import of it ends in that system library. Point the
    # re-export at the provider the same way; it cannot be made weak.
    rex, rex_unresolved = [], []
    for e in reexports(m):
        if not 0 < e["ordinal"] <= len(libs):
            continue
        lib = libs[e["ordinal"] - 1]
        name = e["imported"]
        if not lib.startswith(SYSTEM_PREFIXES):
            continue
        has = osdb.provides(lib, name)
        if has is None:
            continue
        fw = next((f for f, flib, syms in frameworks if name in syms and (flib is None or flib == lib)), None)
        if has and not (name in replace and fw):
            continue
        others = [] if has else osdb.other_owners(lib, name)
        if has or (fw and len(others) != 1):
            rex.append((e, f"@rpath/{fw}.framework/{fw}", fw))
        elif len(others) == 1:
            rex.append((e, others[0], None))
        else:
            rex_unresolved.append((lib, name))
    return {"retarget": retarget, "weak": weak, "unresolved": unresolved, "absent_libs": absent_libs,
            "kept": kept, "reexport": rex, "reexport_unresolved": rex_unresolved,
            "frameworks": sorted({fw for _i, _l, fw in retarget + rex if fw})}


def dylib_command(path: str, kind: int = LC_LOAD_DYLIB) -> bytes:
    install = path.encode() + b"\0"
    size = (24 + len(install) + 7) & ~7
    return (struct.pack("<IIIIII", kind, size, 24, 2, 0x10000, 0x10000) + install).ljust(size, b"\0")


def apply_imports(m: MachO, plan: dict) -> list[tuple[int, int]]:
    """Apply plan_imports in place. Libraries the app needs are added as load commands; a library that
    does not exist on the target iOS gives its slot (its ordinal) to one of them, so its imports that
    were not retargeted look there and, being weak, bind to NULL if absent. Returns changed ranges."""
    if not (plan["retarget"] or plan["weak"] or plan["absent_libs"] or plan.get("reexport")):
        return []
    libs = [l["path"] for l in m.libs]
    needed = []
    for _imp, lib, _fw in plan["retarget"] + plan.get("reexport", []):
        if lib not in libs and lib not in needed:
            needed.append(lib)
    slots = [l for l in m.libs if l["path"] in plan["absent_libs"]]
    reuse = {s["cmd"]: lib for s, lib in zip(slots, needed)}
    append = needed[len(slots):]
    # Rebuild the load command area.
    out = bytearray()
    for off, cmd, size in m.cmds:
        if off in reuse:
            out += dylib_command(reuse[off])
        elif cmd == LC_LOAD_DYLIB and any(l["cmd"] == off and l["path"] in plan["absent_libs"] for l in m.libs):
            out += struct.pack("<I", LC_LOAD_WEAK_DYLIB) + m.m[off + 4:off + size]
        else:
            out += m.m[off:off + size]
    for lib in append:
        out += dylib_command(lib)
    if 32 + len(out) > m.first_section:
        raise EngineError(f"no room for the load commands: {32 + len(out) - m.first_section} bytes short")
    m.m[32:m.first_section] = bytes(out) + b"\0" * (m.first_section - 32 - len(out))
    struct.pack_into("<II", m.m, 16, len(m.cmds) + len(append), len(out))
    m.parse()
    libs = [l["path"] for l in m.libs]
    ordinal = {lib: i + 1 for i, lib in enumerate(libs)}
    moved, edits = {}, []
    for imp, lib, _fw in plan["retarget"]:
        new = ordinal[lib]
        if new == imp["ordinal"]:
            continue
        if imp["width"] == 16:
            w = struct.unpack_from("<Q", m.m, imp["entry"])[0]
            struct.pack_into("<Q", m.m, imp["entry"], (w & ~0xFFFF) | new)
        elif new < 0xF0:
            w = struct.unpack_from("<I", m.m, imp["entry"])[0]
            struct.pack_into("<I", m.m, imp["entry"], (w & ~0xFF) | new)
        else:
            raise EngineError("too many libraries for this import format")
        moved[(imp["ordinal"], imp["name"])] = new
    for imp in plan["weak"]:
        if imp["width"] == 16:
            w = struct.unpack_from("<Q", m.m, imp["entry"])[0]
            struct.pack_into("<Q", m.m, imp["entry"], w | (1 << 16))
        else:
            w = struct.unpack_from("<I", m.m, imp["entry"])[0]
            struct.pack_into("<I", m.m, imp["entry"], w | (1 << 8))
    if m.symtab and moved:                         # keep nlist two-level ordinals in step
        symoff, nsyms, stroff, _ = m.symtab
        for i in range(nsyms):
            e = symoff + 16 * i
            if m.m[e + 4] & 0x0F == 0x01 and m.m[e + 7]:
                key = (m.m[e + 7], None)
                if not any(k[0] == key[0] for k in moved):
                    continue
                strx = struct.unpack_from("<I", m.m, e)[0]
                name = bytes(m.m[stroff + strx:m.m.find(b"\0", stroff + strx)]).decode(errors="replace")
                if (m.m[e + 7], name) in moved:
                    m.m[e + 7] = moved[(m.m[e + 7], name)]
                    edits.append((e + 7, 1))
    for e, lib, _fw in plan.get("reexport", []):
        new = ordinal[lib]
        if e["width"] != 1 or new >= 0x80:
            raise EngineError(f"re-export of {e['name']}: library ordinal {new} does not fit in place")
        m.m[e["at"]] = new
        edits.append((e["at"], 1))
    edits += [(imp["entry"], imp["width"]) for imp, _l, _f in plan["retarget"]]
    edits += [(imp["entry"], imp["width"]) for imp in plan["weak"]]
    return [(0, m.first_section)] + [(m.va_of(o), n) for o, n in edits]


# ---- 3. __DATA_CONST -------------------------------------------------------------------------
def clear_read_only(m: MachO) -> bool:
    seg = m.segment("__DATA_CONST")
    if not seg or not seg["flags"] & SG_READ_ONLY:
        return False
    struct.pack_into("<I", m.m, seg["cmd"] + 68, seg["flags"] & ~SG_READ_ONLY)
    return True


# ---- checking ------------------------------------------------------------------------------------
def only_these_changed(original: Path, patched: Path, allowed_va: list[tuple[int, int]], grown: bool = False) -> None:
    """Refuse the result if any byte of the original segments differs outside the load commands and
    the intended edits. __LINKEDIT is compared too unless a segment was inserted (it then moved and its
    fixups table gained an entry; dyld's own checks and the tests cover that case)."""
    a, b = MachO(original, write=False), MachO(patched, write=False)
    try:
        ranges = sorted((b.off(va) if va else 0, n) for va, n in allowed_va)
        starts = [r[0] for r in ranges]
        if a.room() < 0 or b.first_section != a.first_section:
            raise EngineError("the load command area changed size")
        for seg in a.segments:
            if (seg["name"] == "__LINKEDIT" and grown) or not seg["filesize"]:
                continue
            lo = seg["fileoff"] if seg["name"] != "__TEXT" else a.first_section
            hi = seg["fileoff"] + seg["filesize"]
            o2 = b.off(seg["vmaddr"]) - seg["fileoff"]
            pos = lo
            while pos < hi:
                n = min(1 << 22, hi - pos)
                x, y = a.m[pos:pos + n], b.m[pos + o2:pos + o2 + n]
                if x != y:
                    for i in _differences(x, y):
                        fo = pos + o2 + i
                        k = bisect.bisect_right(starts, fo) - 1
                        if k < 0 or fo >= ranges[k][0] + ranges[k][1]:
                            raise EngineError(f"byte at {seg['vmaddr'] + pos - seg['fileoff'] + i:#x} in {seg['name']} "
                                              "changed outside the intended edits")
                pos += n
    finally:
        a.close(); b.close()


def _differences(x: bytes, y: bytes, base: int = 0, block: int = 4096):
    """Offsets where x and y differ, narrowing down by blocks (fast when differences are few)."""
    for i in range(0, len(x), block):
        a, b = x[i:i + block], y[i:i + block]
        if a == b:
            continue
        if block <= 16:
            yield from (base + i + j for j in range(len(a)) if a[j] != b[j])
        else:
            yield from _differences(a, b, base + i, block // 16)


# ---- one binary -------------------------------------------------------------------------------
def patch_file(path: Path, osdb: OSSymbols, frameworks, replace: set[str], debug=None,
               app_gaps: dict[str, set[str]] | None = None) -> dict:
    """Make the Mach-O at `path` load on the target iOS. Returns a report."""
    report = {"names": 0, "segment": None, "retargeted": {}, "weak": [], "unresolved": [], "read_only_cleared": False}
    original = path.with_name(path.name + ".zircon-orig")
    shutil.copyfile(path, original)
    allowed = []
    try:
        m = MachO(path)
        try:
            if m.cryptid:
                raise EngineError("the binary is encrypted")
            names = plan_names(m, debug)
            # Failure witnesses only matter where the target's concurrency library lacks Failure.
            failure = imports_failure(m) and osdb.provides(CONCURRENCY, "_$s7FailureSciTl") is not True
            fails = plan_failure_witnesses(m) if failure else []
            need = (names["need"] if names else 0) + (FAILURE_RECORD * len(fails) + 16 if fails else 0)
            lo, hi = text_padding(m)
            if need > hi - lo:
                m.close()
                size = (need + PAGE - 1) & ~(PAGE - 1)
                grown = path.with_name(path.name + ".zircon-grown")
                at = insert_segment(path, grown, "__ZRNAMES", size, debug)
                os.replace(grown, path)
                m = MachO(path)
                names = plan_names(m, debug)
                lo, hi = at, at + size
                report["segment"] = {"name": "__ZRNAMES", "vmaddr": hex(at), "size": size}
            if names:
                allowed += write_names(m, names, lo, hi)
                report["names"] = len(names["names"])
                report["unreferenced"] = len(names["unreferenced"])
                left = plan_names(m)
                if left and left["names"]:
                    raise EngineError(f"{len(left['names'])} names with an Objective-C protocol reference are still referenced")
            if failure:
                fails = plan_failure_witnesses(m)      # after the names: a witness may point at a new name
                allowed += write_failure_witnesses(m, fails, lo, hi)
                report["failure_witnesses"] = len(fails)
                report["failure_unsupported"] = sorted({w["text"] for w in fails if w["kind"] == W_UNSUPPORTED})
                replace = set(replace) | FAILURE_ROUTED
            report["parameter_packs"] = parameter_pack_types(m)
            plan = plan_imports(m, osdb, frameworks, replace, app_gaps)
            allowed += apply_imports(m, plan)
            report["read_only_cleared"] = clear_read_only(m)
            for _imp, lib, _fw in plan["retarget"]:
                report["retargeted"][lib] = report["retargeted"].get(lib, 0) + 1
            report["weak"] = sorted({i["name"] for i in plan["weak"]})
            report["unresolved"] = plan["unresolved"]
            report["frameworks"] = plan["frameworks"]
            report["absent_libs"] = plan["absent_libs"]
            report["kept"] = plan["kept"]
            report["reexports_retargeted"] = len(plan["reexport"])
            report["reexport_unresolved"] = plan["reexport_unresolved"]
        finally:
            m.close()
        only_these_changed(original, path, allowed, grown=bool(report["segment"]))
    finally:
        original.unlink(missing_ok=True)
    return report


def wanted_symbols(paths: list[Path]) -> set[str]:
    names = set()
    for p in paths:
        try:
            m = MachO(p, write=False)
        except (EngineError, ValueError, OSError):
            continue
        try:
            c = m.chained()
            names |= {i["name"] for i in (c["imports"] if c else [])}
            names |= {e["imported"] for e in reexports(m)}
        finally:
            m.close()
    return names


def live_check(paths: list[Path], osdb: OSSymbols) -> None:
    """On an iPhone, confirm on the running system the libraries and imports the database says are missing."""
    libs = set()
    for p in paths:
        m = MachO(p, write=False)
        try:
            libs |= {l["path"] for l in m.libs if l["path"].startswith(SYSTEM_PREFIXES) and not osdb.exists(l["path"])}
        finally:
            m.close()
    osdb.confirm_live_libs(sorted(libs))
    pairs = set()
    for p in paths:
        m = MachO(p, write=False)
        try:
            c = m.chained()
            libs = [l["path"] for l in m.libs]
            for imp in (c["imports"] if c else []):
                if 0 < imp["ordinal"] <= len(libs):
                    lib = libs[imp["ordinal"] - 1]
                    if lib.startswith(SYSTEM_PREFIXES) and osdb.exists(lib) and osdb.provides(lib, imp["name"]) is False:
                        pairs.add((lib, imp["name"]))
            for e in reexports(m):
                if 0 < e["ordinal"] <= len(libs):
                    lib = libs[e["ordinal"] - 1]
                    if lib.startswith(SYSTEM_PREFIXES) and osdb.exists(lib) and osdb.provides(lib, e["imported"]) is False:
                        pairs.add((lib, e["imported"]))
        finally:
            m.close()
    osdb.confirm_live(sorted(pairs))
