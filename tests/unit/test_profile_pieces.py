"""Round trip of the "pieces" profile format, used when patching adds a segment and the binary grows."""
import hashlib
import random
import struct
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MAKER = SourceFileLoader("make_patch_profile", str(REPO / "tools" / "make_patch_profile.py")).load_module()
PATCHER = SourceFileLoader("zircon_patcher_pieces", str(REPO / "patcher" / "zircon")).load_module()

PAGE = 0x4000


def macho(segments: list[tuple[bytes, bytes]], sig_size: int = 0x200) -> bytes:
    """A thin 64-bit Mach-O: one LC_SEGMENT_64 per (name, content) laid out back to back after a header
    page, then an LC_CODE_SIGNATURE whose space follows the last segment."""
    cmds, off = b"", PAGE
    for name, content in segments:
        cmds += struct.pack("<II16sQQQQIIII", 0x19, 72, name, 0, len(content), off, len(content), 0, 0, 0, 0)
        off += len(content)
    cmds += struct.pack("<IIII", 0x1D, 16, off, sig_size)
    header = struct.pack("<IIIIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, len(segments) + 1, len(cmds), 0, 0)
    head = (header + cmds).ljust(PAGE, b"\0")
    return head + b"".join(c for _n, c in segments) + b"\xee" * sig_size


class PiecesTest(unittest.TestCase):
    def test_grown_binary_round_trips(self):
        rng = random.Random(7)
        text = bytes(rng.randrange(256) for _ in range(4 * PAGE))
        linkedit = bytes(rng.randrange(256) for _ in range(3 * PAGE))
        original = macho([(b"__TEXT", text), (b"__LINKEDIT", linkedit)])
        patched_text = bytearray(text)
        patched_text[PAGE + 5:PAGE + 9] = b"ZRCN"
        names = b"$s4Demo4NameV\0" * 50
        rebuilt = linkedit[:1000] + linkedit[1240:9000] + b"new-import\0" + linkedit[9000:]
        patched = macho([(b"__TEXT", bytes(patched_text)), (b"__ZRNAMES", names.ljust(PAGE, b"\0")),
                         (b"__LINKEDIT", rebuilt)])
        a, b = MAKER.body(Path(self.write("a", original))), MAKER.body(Path(self.write("b", patched)))
        ops, blob, new_bytes = MAKER.pieces(a, b)
        self.assertLess(new_bytes, PAGE + 200)                # only the new segment and edits are stored
        spec = {"body_size": len(a), "original_sha256": hashlib.sha256(a).hexdigest(),
                "patched_sha256": hashlib.sha256(b).hexdigest(), "patched_size": len(b),
                "pieces": ops, "data": blob}
        target = Path(self.write("target", original))
        PATCHER.patch_binary(target, spec, "Demo")
        out = target.read_bytes()
        self.assertEqual(out[:len(b)], b)
        self.assertEqual(len(out), len(b) + 0x200)            # room for ldid's signature

    def test_wrong_original_is_refused(self):
        rng = random.Random(8)
        original = macho([(b"__TEXT", bytes(rng.randrange(256) for _ in range(PAGE)))])
        body = MAKER.body(Path(self.write("o", original)))
        spec = {"body_size": len(body), "original_sha256": "0" * 64, "patched_sha256": "0" * 64,
                "patched_size": len(body), "pieces": [["copy", 0, len(body)]], "data": ""}
        with self.assertRaises(PATCHER.Stop):
            PATCHER.patch_binary(Path(self.write("t", original)), spec, "Demo")

    def write(self, name: str, data: bytes) -> str:
        if not hasattr(self, "tmp"):
            self.tmp = tempfile.TemporaryDirectory()
            self.addCleanup(self.tmp.cleanup)
        path = Path(self.tmp.name) / name
        path.write_bytes(data)
        return str(path)


if __name__ == "__main__":
    unittest.main()
