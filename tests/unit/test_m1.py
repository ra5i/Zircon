"""Milestone 1 unit tests. All fixtures are synthetic and generated here."""
import io
import os
import plistlib
import stat
import struct
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "core"))

from zircon import importer  # noqa: E402
from zircon.importer import ImportError_, import_input, validate_member_name  # noqa: E402
from zircon.inventory import build_inventory, validate  # noqa: E402
from zircon.macho import parse_macho  # noqa: E402


def fake_macho(cryptid=0, minos=(15, 4, 0), sdk=(16, 0, 0), uuid=bytes(range(16))) -> bytes:
    """Thin little-endian arm64 MH_EXECUTE with LC_UUID, LC_BUILD_VERSION, LC_ENCRYPTION_INFO_64."""
    v = lambda t: (t[0] << 16) | (t[1] << 8) | t[2]
    cmds = struct.pack("<II", 0x1B, 24) + uuid
    cmds += struct.pack("<IIIIII", 0x32, 24, 2, v(minos), v(sdk), 0)
    cmds += struct.pack("<IIIIII", 0x2C, 24, 0x4000, 0x1000, cryptid, 0)
    hdr = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, 3, len(cmds), 0x85, 0)
    return hdr + cmds + b"\0" * 64


def fat(*thins: bytes) -> bytes:
    n = len(thins)
    off = 0x4000
    hdr = struct.pack(">II", 0xCAFEBABE, n)
    body = b""
    for t in thins:
        hdr += struct.pack(">iiIII", 0x0100000C, 0, off + len(body), len(t), 14)
        body += t
    return hdr + b"\0" * (off - len(hdr)) + body


def info(bid="com.example.app", exe="App", minos="15.4", **extra) -> bytes:
    d = {"CFBundleIdentifier": bid, "CFBundleExecutable": exe, "CFBundleShortVersionString": "1.0",
         "CFBundleVersion": "7", "MinimumOSVersion": minos, "UIDeviceFamily": [1, 2], **extra}
    return plistlib.dumps(d, fmt=plistlib.FMT_BINARY)


def make_zip(path: Path, members: list, symlinks: dict | None = None):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in members:
            zi = zipfile.ZipInfo(name)
            zi.external_attr = (0o100755 if name.endswith("/App") else 0o100644) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(zi, data)
        for name, target in (symlinks or {}).items():
            zi = zipfile.ZipInfo(name)
            zi.create_system = 3
            zi.external_attr = (stat.S_IFLNK | 0o777) << 16
            z.writestr(zi, target)


GOOD = [
    ("Payload/App.app/Info.plist", info(API_KEY="hunter2")),
    ("Payload/App.app/App", fake_macho(cryptid=1)),
    ("Payload/App.app/Frameworks/K.framework/Info.plist", info("com.example.k", "K", "16.0")),
    ("Payload/App.app/Frameworks/K.framework/K", fat(fake_macho(minos=(16, 0, 0)))),
    ("Payload/App.app/PlugIns/Share.appex/Info.plist",
     info("com.example.app.share", "Share", NSExtension={"NSExtensionPointIdentifier": "com.apple.share-services"})),
    ("Payload/App.app/PlugIns/Share.appex/Share", fake_macho()),
    ("Payload/App.app/config.plist", plistlib.dumps({"client_secret": "zzz", "x": 1})),
    ("Payload/App.app/mystery.blob", b"\x13\x37" * 40),
    ("Payload/App.app/logo.png", b"\x89PNG\r\n\x1a\n" + b"0" * 10),
]


class T(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.work = self.tmp / "work"

    def zipf(self, members, **kw):
        p = self.tmp / f"in{len(list(self.tmp.iterdir()))}.ipa"
        make_zip(p, members, **kw)
        return p

    def test_member_name_rules(self):
        self.assertEqual(validate_member_name("../x"), "path-traversal")
        self.assertEqual(validate_member_name("a/../../x"), "path-traversal")
        self.assertEqual(validate_member_name("/etc/passwd"), "absolute-path")
        self.assertEqual(validate_member_name("C:/x"), "absolute-path")
        self.assertEqual(validate_member_name("a\\b"), "backslash-in-name")
        self.assertIsNone(validate_member_name("Payload/A.app/x"))

    def test_traversal_and_absolute_skipped_not_written(self):
        p = self.zipf(GOOD + [("../evil.txt", b"x"), ("/abs.txt", b"x")])
        r = import_input(p, self.work)
        reasons = {s["reason"] for s in r.skipped}
        self.assertTrue({"path-traversal", "absolute-path"} <= reasons)
        self.assertFalse((self.work / "evil.txt").exists())
        self.assertFalse((self.tmp / "evil.txt").exists())

    def test_escaping_symlink_rejected_internal_kept(self):
        p = self.zipf(GOOD, symlinks={"Payload/App.app/out": "../../../../etc",
                                      "Payload/App.app/abs": "/etc",
                                      "Payload/App.app/ok": "logo.png",
                                      "Payload/App.app/dirlink": "."})
        p2 = self.zipf(GOOD, symlinks={"Payload/App.app/dirlink": "."})
        r = import_input(p, self.work)
        reasons = {s["member"]: s["reason"] for s in r.skipped}
        self.assertEqual(reasons["Payload/App.app/out"], "symlink-escapes-root")
        self.assertEqual(reasons["Payload/App.app/abs"], "symlink-escapes-root")
        self.assertTrue(os.path.islink(Path(r.root_dir) / "Payload/App.app/ok"))
        r2 = import_input(p2, self.tmp / "work2")
        link = Path(r2.root_dir) / "Payload/App.app/dirlink"
        self.assertTrue(link.is_symlink())
        self.assertEqual(link.resolve(), (Path(r2.root_dir) / "Payload/App.app").resolve())

    def test_path_through_symlink_rejected(self):
        p = self.zipf(GOOD + [("Payload/App.app/d/x", b"1")],
                      symlinks={"Payload/App.app/d": ".."})
        r = import_input(p, self.work)
        reasons = {s["member"]: s["reason"] for s in r.skipped}
        self.assertEqual(reasons["Payload/App.app/d/x"], "path-through-symlink")

    def test_case_collision(self):
        p = self.zipf(GOOD + [("Payload/App.app/Logo.PNG", b"x")])
        r = import_input(p, self.work)
        self.assertTrue(any(s["reason"].startswith("case-or-unicode-collision") for s in r.skipped))

    def test_implicit_parent_case_collision(self):
        p = self.zipf(GOOD + [("Payload/App.app/Foo/x", b"1"), ("Payload/App.app/foo/y", b"2")])
        r = import_input(p, self.work)
        self.assertTrue(any(s["member"] == "Payload/App.app/foo/y" and s["reason"].startswith("case-or")
                            for s in r.skipped))

    def test_crc_failure(self):
        p = self.zipf([("Payload/App.app/a", b"A" * 5000)])
        data = bytearray(p.read_bytes())
        i = data.find(b"Payload/App.app/a") + len("Payload/App.app/a") + 3
        data[i] ^= 0xFF
        p.write_bytes(bytes(data))
        with self.assertRaises(ImportError_):
            import_input(p, self.work)

    def test_zip_bomb_rejected(self):
        old = importer.RATIO_MIN_SIZE
        importer.RATIO_MIN_SIZE = 1 << 20
        try:
            p = self.zipf([("Payload/App.app/bomb", b"\0" * (8 << 20))])
            with self.assertRaises(ImportError_):
                import_input(p, self.work)
        finally:
            importer.RATIO_MIN_SIZE = old

    def test_total_expansion_limit(self):
        old = importer.MAX_TOTAL_UNCOMPRESSED
        importer.MAX_TOTAL_UNCOMPRESSED = 100
        try:
            with self.assertRaises(ImportError_):
                import_input(self.zipf(GOOD), self.work)
        finally:
            importer.MAX_TOTAL_UNCOMPRESSED = old

    def test_not_zip(self):
        p = self.tmp / "x.ipa"
        p.write_bytes(b"nope")
        with self.assertRaises(ImportError_):
            import_input(p, self.work)

    def test_duplicate_app_bundles_reported(self):
        p = self.zipf(GOOD + [("Payload/Other.app/Info.plist", info("o", "O"))])
        r = import_input(p, self.work)
        self.assertEqual(r.app_bundles, ["Payload/App.app", "Payload/Other.app"])
        self.assertTrue(any("exactly one" in w for w in r.warnings))

    def test_original_unchanged_and_reuse(self):
        from zircon.hashing import sha256_file
        p = self.zipf(GOOD)
        before = sha256_file(p)
        r1 = import_input(p, self.work)
        r2 = import_input(p, self.work)
        self.assertEqual(before, sha256_file(p))
        self.assertEqual(r1.source_sha256, before)
        self.assertTrue(r2.reused)

    def test_macho_parser(self):
        p = self.tmp / "m"
        p.write_bytes(fake_macho(cryptid=1, minos=(15, 4, 0)))
        m = parse_macho(p)
        s = m["slices"][0]
        self.assertEqual((s["cpu"], s["filetype"], s["minos"], s["sdk"], s["cryptid"], s["platform"]),
                         ("arm64", "execute", "15.4.0", "16.0.0", 1, "ios"))
        self.assertEqual(s["uuid"], "00010203-0405-0607-0809-0A0B0C0D0E0F")
        p.write_bytes(fat(fake_macho(), fake_macho(cryptid=1)))
        m = parse_macho(p)
        self.assertTrue(m["fat"])
        self.assertEqual([x["cryptid"] for x in m["slices"]], [0, 1])
        p.write_bytes(b"\xca\xfe\xba\xbe\x00\x00\x00\x34" + b"\0" * 100)   # Java class
        self.assertIn("error", parse_macho(p))
        p.write_bytes(b"\xcf\xfa\xed\xfe" + b"\0" * 3)                     # truncated
        self.assertIn("error", parse_macho(p))

    def test_inventory_end_to_end(self):
        inv = build_inventory(self.zipf(GOOD), self.work, "unit-test")
        validate(inv)
        kinds = {b["path"]: b["kind"] for b in inv["bundles"]}
        self.assertEqual(kinds["Payload/App.app"], "app")
        self.assertEqual(kinds["Payload/App.app/Frameworks/K.framework"], "framework")
        self.assertEqual(kinds["Payload/App.app/PlugIns/Share.appex"], "appex")
        app = next(b for b in inv["bundles"] if b["kind"] == "app")
        self.assertEqual((app["bundle_id"], app["minimum_os"], app["executable_cryptid"]),
                         ("com.example.app", "15.4", 1))
        files = {f["path"]: f for f in inv["files"]}
        self.assertEqual(files["Payload/App.app/mystery.blob"]["type"], "unknown")
        self.assertEqual(files["Payload/App.app/logo.png"]["type"], "png")
        self.assertEqual(files["Payload/App.app/Frameworks/K.framework/K"]["archs"], ["arm64"])
        self.assertEqual(files["Payload/App.app/PlugIns/Share.appex/Share"]["owner_bundle"],
                         "Payload/App.app/PlugIns/Share.appex")
        # Privacy: secret-looking values are never exported.
        blob = str(inv)
        self.assertNotIn("hunter2", blob)
        self.assertNotIn("zzz", blob)
        self.assertEqual(inv["plists"]["Payload/App.app/Info.plist"]["raw_selected"].get("API_KEY"), None)
        self.assertIn("client_secret", inv["plists"]["Payload/App.app/config.plist"]["possible_secret_keys"])
        ext = inv["plists"]["Payload/App.app/PlugIns/Share.appex/Info.plist"]["interpretation"]
        self.assertEqual(ext["extension_point"], "com.apple.share-services")

    def test_app_directory_input(self):
        src = self.tmp / "Dir.app"
        src.mkdir()
        (src / "Info.plist").write_bytes(info())
        (src / "App").write_bytes(fake_macho())
        inv = build_inventory(src, self.work)
        validate(inv)
        self.assertEqual(inv["source"]["kind"], "app")
        self.assertEqual(inv["app_bundles"], ["Payload/Dir.app"])


if __name__ == "__main__":
    unittest.main()
