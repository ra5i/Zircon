"""The universal engine (library/engine/zircon_engine.py) on small synthetic Mach-O files: growing a
binary by a segment, rewriting imports and load commands, refusing stray byte changes, and finding
generic types with parameter packs."""
import gzip
import importlib.util
import struct
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("zircon_engine", ROOT / "library" / "engine" / "zircon_engine.py")
E = importlib.util.module_from_spec(spec)
spec.loader.exec_module(E)

BASE = 0x100000000
TEXT_CONST, TYPES, CSTRING, GOT = 0x1200, 0x1100, 0x1300, 0x4000
LIBSYSTEM = "/usr/lib/libSystem.B.dylib"
GONE = "/System/Library/Frameworks/Gone.framework/Gone"
GONE2 = "/System/Library/Frameworks/Gone2.framework/Gone2"
OLD = "/System/Library/Frameworks/Old.framework/Old"
NEW = "/System/Library/Frameworks/New.framework/New"
# (name, ordinal): libraries are 1 libSystem, 2 Gone, 3 Old, 4 Gone2.
IMPORTS = [("_keep", 1), ("_moved", 3), ("_missing", 3), ("_gone", 2), ("_gone2", 4)]


def section(name, seg, va, size, off):
    return struct.pack("<16s16sQQIIIIIIII", name, seg, BASE + va, size, off, 2, 0, 0, 0, 0, 0, 0)


def segment(name, va, vmsize, fileoff, filesize, prot, sections, flags=0):
    return struct.pack("<II16sQQQQIIII", 0x19, 72 + 80 * len(sections), name, 0 if name == b"__PAGEZERO" else BASE + va,
                       vmsize, fileoff, filesize, prot, prot, len(sections), flags) + b"".join(sections)


def fixups_blob() -> bytes:
    starts = 0x20
    seg_starts = struct.pack("<IHHQIHH", 24, 0x4000, 6, 0x4000, 0, 1, 0)       # __DATA_CONST, page 0 at 0
    image = struct.pack("<5I", 4, 0, 0, 20, 0)                                  # PAGEZERO, TEXT, DATA_CONST, LINKEDIT
    imports_off = starts + len(image) + len(seg_starts)
    names = b"\0"
    entries = b""
    for name, ordinal in IMPORTS:
        entries += struct.pack("<I", ordinal | (len(names) << 9))
        names += name.encode() + b"\0"
    symbols_off = imports_off + len(entries)
    head = struct.pack("<7I", 0, starts, imports_off, symbols_off, len(IMPORTS), 1, 0)
    return (head.ljust(starts, b"\0") + image + seg_starts + entries + names).ljust(0x100, b"\0")


def symtab_blob(at: int):
    """Undefined nlist entries for the imports (two-level ordinal in n_desc) and their strings."""
    strings, entries = b"\0", b""
    for name, ordinal in IMPORTS:
        entries += struct.pack("<IBBHQ", len(strings), 0x01, 0, ordinal << 8, 0)
        strings += name.encode() + b"\0"
    return entries, at + len(entries), strings


def trie_blob() -> bytes:
    """Export trie with two re-exports from Old (ordinal 3): _moved (New provides it on the target)
    and _missing (nothing does)."""
    def leaf():
        return bytes([3, 0x08, 3, 0, 0])               # terminal size, REEXPORT, ordinal 3, same name; no children
    root = bytes([0, 2]) + b"_moved\0" + bytes([20]) + b"_missing\0" + bytes([25])
    assert len(root) == 20
    return root + leaf() + leaf()


TRIE_MOVED_ORDINAL, TRIE_MISSING_ORDINAL = 22, 27       # offsets of the ordinals inside the trie
INSTALL_NAME = "@rpath/Lib.framework/Lib"


def build(stub=False, packs=False) -> bytes:
    fx = fixups_blob()
    symoff = 0x8000 + len(fx)
    nl, stroff, strings = symtab_blob(symoff)
    trie_at = stroff + len(strings)
    linkedit = fx + nl + strings + trie_blob()
    text_sections = [] if stub else [
        section(b"__text", b"__TEXT", 0x1000, 0x100, 0x1000),
        section(b"__swift5_types", b"__TEXT", TYPES, 8, TYPES),
        section(b"__const", b"__TEXT", TEXT_CONST, 0x100, TEXT_CONST),
        section(b"__cstring", b"__TEXT", CSTRING, 0x40, CSTRING)]
    cmds = segment(b"__PAGEZERO", 0, BASE, 0, 0, 0, [])
    cmds += segment(b"__TEXT", 0, 0x4000, 0, 0x4000, 5, text_sections)
    cmds += segment(b"__DATA_CONST", 0x4000, 0x4000, 0x4000, 0x4000, 3,
                    [section(b"__got", b"__DATA_CONST", GOT, 0x10, GOT)], flags=E.SG_READ_ONLY)
    cmds += segment(b"__LINKEDIT", 0x8000, 0x4000, 0x8000, len(linkedit), 1, [])
    cmds += struct.pack("<IIII", E.LC_DYLD_CHAINED_FIXUPS, 16, 0x8000, len(fx))
    cmds += struct.pack("<IIIIII", E.LC_SYMTAB, 24, symoff, len(IMPORTS), stroff, len(strings))
    cmds += struct.pack("<IIII", 0x80000033, 16, trie_at, len(trie_blob()))
    cmds += E.dylib_command(INSTALL_NAME, 0xD)
    for lib in (LIBSYSTEM, GONE, OLD, GONE2):
        cmds += E.dylib_command(lib)
    ncmds = 9 + 4
    header = struct.pack("<IIIIIIII", 0xFEEDFACF, 0x0100000C, 0, 6, ncmds, len(cmds), 0, 0)
    f = bytearray(0x8000 + len(linkedit))
    f[:len(header + cmds)] = header + cmds
    # __DATA_CONST: a rebase to __TEXT,__const (next fixup 8 bytes on), then a bind to import 0.
    struct.pack_into("<Q", f, GOT, TEXT_CONST | (2 << 51))
    struct.pack_into("<Q", f, GOT + 8, 1 << 63)
    if not stub:
        f[0x1000:0x1100] = b"\x1f\x20\x03\xd5" * 0x40                     # nop
        f[CSTRING:CSTRING + 10] = b"Pack\0Flat\0"
    if packs:
        # Two generic structs: one with a parameter pack (`each T`), one without.
        def struct_descriptor(at, name_va, pack):
            d = struct.pack("<I", 0x80 | 17) + struct.pack("<i", 0) + struct.pack("<i", name_va - (at + 8))
            d += b"\0" * 16 + b"\0" * 8                                     # access, fields, counts; cache, pattern
            d += struct.pack("<4H", 1, 0, 1, 1 if pack else 0) + bytes([0x81 if pack else 0x80])
            f[at:at + len(d)] = d
        struct_descriptor(TEXT_CONST, CSTRING, True)
        struct_descriptor(TEXT_CONST + 0x40, CSTRING + 5, False)
        struct.pack_into("<ii", f, TYPES, TEXT_CONST - TYPES, TEXT_CONST + 0x40 - (TYPES + 4))
    f[0x8000:0x8000 + len(linkedit)] = linkedit
    return bytes(f)


def os_db(path: Path) -> Path:
    libs = [LIBSYSTEM, OLD, NEW]
    lines = ["zircon-os-db 1 16.1.2"] + [f"L {l}" for l in libs] + [f"A {GONE}", f"A {GONE2}"]
    lines += ["S _keep 0", "S _moved 2"]                    # _moved now lives in New only
    with gzip.open(path, "wt") as f:
        f.write("\n".join(lines) + "\n")
    return path


class EngineTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)

    def file(self, name, data):
        p = self.dir / name
        p.write_bytes(data)
        return p

    def fixups(self, path):
        m = E.MachO(path, write=False)
        try:
            c = m.chained()
            walk = [(m.va_of(o), v) for o, v, _f in m.walk_fixups(c)]
            return [(i["name"], i["ordinal"], i["weak"]) for i in c["imports"]], walk, c["seg_count"], m
        finally:
            m.close()

    def test_insert_segment_keeps_everything_before_linkedit(self):
        src = self.file("in", build())
        dst = self.dir / "out"
        at = E.insert_segment(src, dst, "__ZRNAMES", E.PAGE)
        self.assertEqual(at, BASE + 0x8000)
        before, after = src.read_bytes(), dst.read_bytes()
        m = E.MachO(dst, write=False)
        try:
            names = [s["name"] for s in m.segments]
            self.assertEqual(names, ["__PAGEZERO", "__TEXT", "__DATA_CONST", "__ZRNAMES", "__LINKEDIT"])
            z, le = m.segment("__ZRNAMES"), m.segment("__LINKEDIT")
            self.assertEqual((z["vmaddr"], z["fileoff"], z["filesize"]), (BASE + 0x8000, 0x8000, E.PAGE))
            self.assertEqual((le["vmaddr"], le["fileoff"]), (BASE + 0x8000 + E.PAGE, 0x8000 + E.PAGE))
            symoff, nsyms, stroff, _ = m.symtab
            self.assertEqual(after[symoff:symoff + 16 * nsyms], before[symoff - E.PAGE - 8:symoff - E.PAGE - 8 + 16 * nsyms])
            self.assertEqual(after[stroff:stroff + 7], b"\0_keep\0")
        finally:
            m.close()
        # Fixups: same imports and the same locations and values, one more segment in the table.
        a, b = self.fixups(src), self.fixups(dst)
        self.assertEqual(a[0], b[0])
        self.assertEqual(a[1], b[1])
        self.assertEqual((a[2], b[2]), (4, 5))
        # Section data before __LINKEDIT is untouched, the new segment is zero.
        first = 0x1000                                               # first section
        self.assertEqual(after[first:0x8000], before[first:0x8000])
        self.assertFalse(any(after[0x8000:0x8000 + E.PAGE]))
        E.only_these_changed(src, dst, [], grown=True)

    def test_insert_segment_needs_room(self):
        data = bytearray(build())
        ncmds, size = struct.unpack_from("<II", data, 16)
        data[32 + size:0x1000] = b"\x01" * (0x1000 - 32 - size)           # no free bytes after the commands
        with self.assertRaises(E.EngineError):
            E.insert_segment(self.file("in", bytes(data)), self.dir / "out", "__ZRNAMES", E.PAGE)

    def test_imports_retarget_reuse_absent_slot_and_weaken(self):
        path = self.file("bin", build())
        osdb = E.OSSymbols(os_db(self.dir / "os.zdb"), {n for n, _ in IMPORTS})
        m = E.MachO(path)
        plan = E.plan_imports(m, osdb, [], set())
        self.assertEqual(plan["absent_libs"], [GONE, GONE2])
        self.assertEqual([(i["name"], lib) for i, lib, _ in plan["retarget"]], [("_moved", NEW)])
        self.assertEqual(sorted(i["name"] for i in plan["weak"]), ["_gone", "_gone2", "_missing"])
        self.assertEqual(plan["kept"], 1)
        self.assertEqual([(e["name"], lib) for e, lib, _ in plan["reexport"]], [("_moved", NEW)])
        self.assertEqual(plan["reexport_unresolved"], [(OLD, "_missing")])
        trie = E.export_trie(m)[0]
        changed = E.apply_imports(m, plan)
        cmds = [(l["path"], l["kind"]) for l in m.libs]
        m.close()
        # New takes Gone's slot (ordinal 2); Gone2 stays, weak-linked; nothing is appended.
        self.assertEqual(cmds, [(LIBSYSTEM, E.LC_LOAD_DYLIB), (NEW, E.LC_LOAD_DYLIB), (OLD, E.LC_LOAD_DYLIB),
                                (GONE2, E.LC_LOAD_WEAK_DYLIB)])
        imports, walk, _n, _m = self.fixups(path)
        self.assertEqual(imports, [("_keep", 1, False), ("_moved", 2, False), ("_missing", 3, True),
                                   ("_gone", 2, True), ("_gone2", 4, True)])
        # The nlist ordinal of the retargeted import follows it.
        m = E.MachO(path, write=False)
        # The re-export of _moved now names New's ordinal; _missing still names Old.
        self.assertEqual((m.m[trie + TRIE_MOVED_ORDINAL], m.m[trie + TRIE_MISSING_ORDINAL]), (2, 3))
        self.assertEqual({e["name"]: e["ordinal"] for e in E.reexports(m)}, {"_moved": 2, "_missing": 3})
        symoff = m.symtab[0]
        self.assertEqual(m.m[symoff + 16 * 1 + 7], 2)
        self.assertEqual(m.m[symoff + 16 * 2 + 7], 3)
        m.close()
        E.only_these_changed(self.file("orig", build()), path, changed)

    def test_imports_through_an_app_library_that_passes_a_missing_symbol(self):
        path = self.file("lib", build())
        osdb = E.OSSymbols(os_db(self.dir / "os.zdb"), {n for n, _ in IMPORTS} | {"_missing"})
        self.assertEqual(E.reexport_gaps([path], osdb, [], set()), {INSTALL_NAME: {"_missing"}})
        # An importer of _keep from a library whose re-export of it has no provider: made weak.
        m = E.MachO(path, write=False)
        plan = E.plan_imports(m, osdb, [], set(), {LIBSYSTEM: {"_keep"}})
        m.close()
        self.assertIn((LIBSYSTEM, "_keep"), plan["unresolved"])
        self.assertIn("_keep", [i["name"] for i in plan["weak"]])

    def test_imports_with_nothing_to_do_leave_the_file_alone(self):
        data = build(stub=True)
        path = self.file("stub", data)
        m = E.MachO(path)
        # A stub library: __TEXT has no sections, so the load command area ends at the next segment.
        self.assertEqual(m.first_section, 0x4000)
        plan = {"retarget": [], "weak": [], "unresolved": [], "absent_libs": [], "kept": 0, "frameworks": [],
                "reexport": [], "reexport_unresolved": []}
        self.assertEqual(E.apply_imports(m, plan), [])
        m.close()
        self.assertEqual(path.read_bytes(), data)

    def test_change_outside_the_edits_is_refused(self):
        src = self.file("in", build())
        for where in (GOT + 4, 0x8000 + 0x30):                           # __DATA_CONST, __LINKEDIT
            data = bytearray(build())
            data[where] ^= 0x40
            bad = self.file("bad", bytes(data))
            with self.assertRaises(E.EngineError):
                E.only_these_changed(src, bad, [])
        data = bytearray(build())
        data[GOT + 4] ^= 0x40
        E.only_these_changed(src, self.file("ok", bytes(data)), [(BASE + GOT, 8)])

    def test_parameter_pack_types(self):
        m = E.MachO(self.file("packs", build(packs=True)), write=False)
        self.assertEqual(E.parameter_pack_types(m), ["Pack"])
        m.close()
        m = E.MachO(self.file("plain", build()), write=False)
        self.assertEqual(E.parameter_pack_types(m), [])
        m.close()


if __name__ == "__main__":
    unittest.main()
