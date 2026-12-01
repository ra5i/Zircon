"""Unit tests for core/zircon/import_retarget.py on a tiny binary built here."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "core"))

from zircon.import_retarget import RetargetError, _imports, edit, weaken_library  # noqa: E402

SRC = r'''
#include <CoreFoundation/CoreFoundation.h>
int main(void) { CFRelease(CFStringCreateWithCString(NULL, "x", kCFStringEncodingUTF8)); return 0; }
'''
CF = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"


@unittest.skipUnless(shutil.which("xcrun"), "needs Xcode")
class T(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp())
        (cls.tmp / "a.c").write_text(SRC)
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
        subprocess.check_call(["xcrun", "clang", "-target", "arm64-apple-ios16.1", "-isysroot", sdk,
                               "-framework", "CoreFoundation", "-o", str(cls.tmp / "a"), str(cls.tmp / "a.c")])

    def imports(self, p):
        return {n: (o, w) for _, _, o, w, n in _imports(Path(p).read_bytes())}

    def test_retarget(self):
        out = self.tmp / "r"
        m = edit(self.tmp / "a", out, ["_CFRelease"], CF, "retarget", "@rpath/Fake.framework/Fake")
        imp = self.imports(out)
        self.assertEqual(imp["_CFRelease"][0], m["new_ordinal"])
        self.assertEqual(imp["_CFStringCreateWithCString"][0], m["old_ordinal"])   # untouched
        libs = subprocess.check_output(["otool", "-L", str(out)], text=True)
        self.assertIn("@rpath/Fake.framework/Fake", libs)
        fx = subprocess.check_output(["xcrun", "dyld_info", "-fixups", str(out)], text=True)
        self.assertRegex(fx, r"Fake/_CFRelease")
        nm = subprocess.check_output(["nm", "-m", "-u", str(out)], text=True)
        self.assertRegex(nm, r"_CFRelease \(from Fake\)")
        self.assertRegex(nm, r"_CFStringCreateWithCString \(from CoreFoundation\)")

    def test_second_retarget_reuses_library(self):
        a, b = self.tmp / "s1", self.tmp / "s2"
        m1 = edit(self.tmp / "a", a, ["_CFRelease"], CF, "retarget", "@rpath/Fake.framework/Fake")
        m2 = edit(a, b, ["_CFStringCreateWithCString"], CF, "retarget", "@rpath/Fake.framework/Fake")
        self.assertEqual(m1["new_ordinal"], m2["new_ordinal"])
        libs = subprocess.check_output(["otool", "-L", str(b)], text=True)
        self.assertEqual(libs.count("@rpath/Fake.framework/Fake"), 1)

    def test_weak(self):
        out = self.tmp / "w"
        edit(self.tmp / "a", out, ["_CFRelease"], CF, "weak")
        imp = self.imports(out)
        self.assertEqual(imp["_CFRelease"][1], 1)
        self.assertEqual(imp["_CFStringCreateWithCString"][1], 0)

    def test_only_expected_bytes_change(self):
        out = self.tmp / "d"
        m = edit(self.tmp / "a", out, ["_CFRelease"], CF, "weak")
        a, b = (self.tmp / "a").read_bytes(), out.read_bytes()
        diff = [i for i in range(len(a)) if a[i] != b[i]]
        self.assertEqual(len(diff), 1)   # weak mode: one bit, nothing else
        self.assertEqual(diff[0], m["changes"][0]["offset"] + 1)

    def test_weaken_library(self):
        out = self.tmp / "wl"
        m = weaken_library(self.tmp / "a", out, CF)
        libs = subprocess.check_output(["otool", "-L", str(out)], text=True)
        self.assertRegex(libs, r"CoreFoundation\.framework/CoreFoundation \(.*weak\)")
        a, b = (self.tmp / "a").read_bytes(), out.read_bytes()
        diff = [i for i in range(len(a)) if a[i] != b[i]]
        self.assertTrue(0 < len(diff) <= 4)                       # only the cmd word changed
        self.assertTrue(all(m["changes"][0]["offset"] <= i < m["changes"][0]["offset"] + 4 for i in diff))
        with self.assertRaises(RetargetError):
            weaken_library(out, self.tmp / "wl2", CF)               # already weak
        with self.assertRaises(RetargetError):
            weaken_library(self.tmp / "a", self.tmp / "wl3", "/usr/lib/libnope.dylib")

    def test_refusals(self):
        with self.assertRaises(RetargetError):
            edit(self.tmp / "a", self.tmp / "x", [], CF, "weak")
        with self.assertRaises(RetargetError):
            edit(self.tmp / "a", self.tmp / "x", ["_nope"], CF, "weak")
        with self.assertRaises(RetargetError):
            edit(self.tmp / "a", self.tmp / "x", ["_CFRelease"], "/usr/lib/libfoo.dylib", "weak")
        with self.assertRaises(RetargetError):
            edit(self.tmp / "a", self.tmp / "x", ["_CFRelease"], CF, "retarget")   # no install name


if __name__ == "__main__":
    unittest.main()
