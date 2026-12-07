"""zlab: @rpath imports resolve the way dyld finds them."""
import importlib.machinery
import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
loader = importlib.machinery.SourceFileLoader("zlab", str(ROOT / "tools" / "zlab"))
spec = importlib.util.spec_from_loader("zlab", loader)
zlab = importlib.util.module_from_spec(spec)
loader.exec_module(zlab)


class FakeBaseline:
    def __init__(self, libs):
        self.libs = set(libs)

    def has_library(self, lib):
        return lib in self.libs


class ResolveRpath(unittest.TestCase):
    base = FakeBaseline({"/usr/lib/swift/libswiftCore.dylib"})
    bundled = {"@rpath/WCDBSwift.framework/WCDBSwift": set()}
    search = ["/usr/lib/swift", "@executable_path/Frameworks", "@loader_path/Frameworks"]

    def test_swift_library_found_in_the_os(self):
        self.assertEqual(zlab.resolve_rpath("@rpath/libswiftCore.dylib", self.search, self.bundled, self.base),
                         "/usr/lib/swift/libswiftCore.dylib")

    def test_bundled_framework_skips_the_os_runpath(self):
        lib = "@rpath/WCDBSwift.framework/WCDBSwift"
        self.assertEqual(zlab.resolve_rpath(lib, self.search, self.bundled, self.base), lib)

    def test_swift_library_missing_from_the_os_stays_unresolved(self):
        lib = "@rpath/libswiftObservation.dylib"
        self.assertEqual(zlab.resolve_rpath(lib, self.search, self.bundled, self.base), lib)

    def test_other_install_names_are_untouched(self):
        lib = "/System/Library/Frameworks/UIKit.framework/UIKit"
        self.assertEqual(zlab.resolve_rpath(lib, self.search, self.bundled, self.base), lib)


if __name__ == "__main__":
    unittest.main()
