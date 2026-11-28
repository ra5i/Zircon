"""Unit tests for core/zircon/gate_patch.py on a tiny binary built here."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "core"))

from zircon.gate_patch import find_thunks, patch  # noqa: E402

SRC = r'''
int target(int p, int a, int b, int c) { return p + a + b + c; }
__attribute__((naked, noinline)) int gate17(void) { __asm__("mov w0, #2\n mov w1, #17\n mov w2, #0\n mov w3, #0\n b _target\n"); }
__attribute__((naked, noinline)) int gate26(void) { __asm__("mov w0, #2\n mov w1, #26\n mov w2, #4\n mov w3, #0\n b _target\n"); }
__attribute__((naked, noinline)) int other(void)  { __asm__("mov w0, #3\n mov w1, #17\n mov w2, #0\n mov w3, #0\n b _target\n"); }
int main(void) { return gate17() + gate26() + other(); }
'''


@unittest.skipUnless(shutil.which("xcrun"), "needs Xcode")
class T(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp())
        (cls.tmp / "g.c").write_text(SRC)
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
        subprocess.check_call(["xcrun", "clang", "-target", "arm64-apple-ios16.1", "-isysroot", sdk, "-O1",
                               "-o", str(cls.tmp / "g"), str(cls.tmp / "g.c")])

    def test_find(self):
        v = {(t["platform"], t["version"]) for t in find_thunks(str(self.tmp / "g"))}
        self.assertIn((2, (17, 0, 0)), v)
        self.assertIn((2, (26, 4, 0)), v)
        self.assertIn((3, (17, 0, 0)), v)

    def test_enable_17_only(self):
        out = self.tmp / "p17"
        m = patch(str(self.tmp / "g"), str(out), (17, 9))
        self.assertEqual([c["from"] for c in m["changes"]], ["17.0.0"])
        v = {(t["platform"], t["version"]) for t in find_thunks(str(out))}
        self.assertIn((2, (16, 0, 0)), v)          # 17.0 now requires only 16.0
        self.assertIn((2, (26, 4, 0)), v)          # 26.4 untouched
        self.assertIn((3, (17, 0, 0)), v)          # non-iOS platform untouched

    def test_only_12_bytes_per_gate(self):
        out = self.tmp / "p26"
        patch(str(self.tmp / "g"), str(out), (26, 9))
        a, b = (self.tmp / "g").read_bytes(), out.read_bytes()
        diff = [i for i in range(len(a)) if a[i] != b[i]]
        self.assertTrue(0 < len(diff) <= 24)       # at most 2 gates x 3 instructions' imm bits


if __name__ == "__main__":
    unittest.main()
