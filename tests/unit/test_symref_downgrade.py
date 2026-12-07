"""objc_symref_downgrade only redirects references it can identify by record layout, and refuses
any other byte change. Words that merely land on a name (inside another name, in constant data
without a length field) must stay as they are: rewriting them corrupted Gemini on iOS 16."""
import struct
import tempfile
import unittest
from pathlib import Path

from core.zircon import objc_symref_downgrade as d

BASE = 0x100000000
TYPEREF, CONST, FIELDMD, CSTRING = 0x4000, 0x4100, 0x4140, 0x4160
PROTOREFS, OBJC_CONST, KEYPATH = 0x8000, 0x8010, 0x8040
NAME_A, NAME_B, RECORD = 0x4000, 0x4020, 0x4080
NOISE_IN_TYPEREF, CACHE, NOISE_IN_CONST = 0x4040, 0x4100, 0x4110


def section(name, seg, va, size):
    return struct.pack("<16s16sQQIIIIIIII", name, seg, BASE + va, size, va, 2, 0, 0, 0, 0, 0, 0)


def segment(name, va, size, fileoff, filesize, prot, sections):
    return struct.pack("<II16sQQQQIIII", 0x19, 72 + 80 * len(sections), name, 0 if name == b"__PAGEZERO" else BASE + va,
                       size, fileoff, filesize, prot, prot, len(sections), 0) + b"".join(sections)


def rel(at, target):
    return struct.pack("<i", target - at)


def build() -> bytes:
    cmds = segment(b"__PAGEZERO", 0, BASE, 0, 0, 0, [])
    cmds += segment(b"__TEXT", 0, 0x8000, 0, 0x8000, 5, [
        section(b"__swift5_typeref", b"__TEXT", TYPEREF, 0x100),
        section(b"__const", b"__TEXT", CONST, 0x40),
        section(b"__swift5_fieldmd", b"__TEXT", FIELDMD, 0x20),
        section(b"__cstring", b"__TEXT", CSTRING, 0x20)])
    cmds += segment(b"__DATA_CONST", 0x8000, 0x4000, 0x8000, 0x4000, 3, [
        section(b"__objc_protorefs", b"__DATA_CONST", PROTOREFS, 8),
        section(b"__objc_const", b"__DATA_CONST", OBJC_CONST, 0x20),
        section(b"__const", b"__DATA_CONST", KEYPATH, 0x40)])
    cmds += segment(b"__LINKEDIT", 0xC000, 0x4000, 0xC000, 0x10, 1, [])
    header = struct.pack("<IIIIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, 4, len(cmds), 0, 0)
    f = bytearray(0xC010)
    f[:len(header + cmds)] = header + cmds

    def put(off, data):
        f[off:off + len(data)] = data
    # Name A: <ObjC protocol ref>_p  (8 bytes with NUL); name B: Si.
    put(NAME_A, b"\x0c" + rel(BASE + NAME_A + 1, BASE + RECORD) + b"_p\0")
    put(NAME_B, b"Si\0")
    put(RECORD, rel(BASE + RECORD, BASE + PROTOREFS))
    # Decoy inside __swift5_typeref: a word that lands on name A.
    put(NOISE_IN_TYPEREF, rel(BASE + NOISE_IN_TYPEREF, BASE + NAME_A))
    # Demangling cache {relative name, length} (real) and a decoy in __const with no length.
    put(CACHE, rel(BASE + CACHE, BASE + NAME_A) + struct.pack("<i", 7))
    put(NOISE_IN_CONST, rel(BASE + NOISE_IN_CONST, BASE + NAME_A) + struct.pack("<i", 0x7777))
    # Field record type name (real).
    put(FIELDMD, rel(BASE + FIELDMD, BASE + NAME_A))
    put(CSTRING, b"NSCoding\0")
    # Protocol ref slot and protocol_t, as DYLD_CHAINED_PTR_64_OFFSET rebases.
    put(PROTOREFS, struct.pack("<Q", OBJC_CONST))
    put(OBJC_CONST + 8, struct.pack("<Q", CSTRING))
    # Key path pattern {once, generic env, root, leaf, KVC, buffer header, components}. Type
    # references point at name + 1. Root (A) and the type between the two components (A) are real;
    # the leaf (B) has nothing to rewrite; the computed component's id also lands on A + 1 but is
    # not a type reference and must stay.
    kp = KEYPATH
    put(kp, rel(kp, OBJC_CONST + 0x18))                     # once cache, in __DATA_CONST
    put(kp + 8, rel(kp + 8, NAME_A + 1))
    put(kp + 12, rel(kp + 12, NAME_B + 1))
    put(kp + 20, struct.pack("<I", 20))                     # components: 20 bytes
    put(kp + 24, struct.pack("<I", 0x02000000))             # computed, get-only, id resolved
    put(kp + 28, rel(kp + 28, NAME_A + 1))                  # decoy: the id
    put(kp + 36, rel(kp + 36, NAME_A + 1))                  # intermediate type
    put(kp + 40, struct.pack("<I", 0x01000008))             # struct stored property at offset 8
    return bytes(f)


class DowngradeTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.src, self.dst = Path(self.tmp.name, "in"), Path(self.tmp.name, "out")
        self.src.write_bytes(build())

    def test_only_layout_references_are_redirected(self):
        r = d.downgrade(self.src, self.dst)
        self.assertEqual(r["rewritten"], 1)
        before, after = self.src.read_bytes(), self.dst.read_bytes()
        new = int(r["names"][0]["new"], 16)
        o = new - BASE
        self.assertEqual(after[o:o + after.index(b"\0", o) - o], b"So8NSCodingP_p")
        # Real references now point at the copy; the cache gets the new length.
        self.assertEqual(FIELDMD + struct.unpack_from("<i", after, FIELDMD)[0], o)
        self.assertEqual(CACHE + struct.unpack_from("<i", after, CACHE)[0], o)
        self.assertEqual(struct.unpack_from("<i", after, CACHE + 4)[0], len(b"So8NSCodingP_p"))
        # Decoys and every name are untouched.
        for off in (NOISE_IN_TYPEREF, NOISE_IN_CONST, NOISE_IN_CONST + 4):
            self.assertEqual(after[off:off + 4], before[off:off + 4])
        self.assertEqual(after[TYPEREF:TYPEREF + 0x100], before[TYPEREF:TYPEREF + 0x100])
        self.assertEqual(d.remaining(self.dst), [])
        # Key path type references keep their +1 tag; the leaf and the component id are untouched.
        for word in (KEYPATH + 8, KEYPATH + 36):
            self.assertEqual(word + struct.unpack_from("<i", after, word)[0], o + 1)
        for off in (KEYPATH + 12, KEYPATH + 28):
            self.assertEqual(after[off:off + 4], before[off:off + 4])

    def test_change_outside_the_edits_is_refused(self):
        E = d._engine()
        changed = Path(self.tmp.name, "changed")
        data = bytearray(build())
        data[NAME_B] ^= 0xFF
        changed.write_bytes(data)
        with self.assertRaises(E.EngineError):
            E.only_these_changed(self.src, changed, [(BASE + CACHE, 8)])
        E.only_these_changed(self.src, self.src, [])     # unchanged passes


if __name__ == "__main__":
    unittest.main()
