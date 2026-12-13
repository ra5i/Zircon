"""End-to-end tests for patcher/zircon against the sample-app fixture.

Needs Xcode (to build the fixture) and ldid. Set ZIRCON_TEST_PYTHON to run the
patcher under another interpreter, e.g. the Python 3.9 that Procursus ships.
"""
import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import plistlib
import struct
import unittest
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
FIXTURE = REPO / "tests" / "fixtures" / "sample-app"
PATCHER = REPO / "patcher" / "zircon"
PYTHON = os.environ.get("ZIRCON_TEST_PYTHON", sys.executable)


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


@unittest.skipUnless(shutil.which("xcrun") and shutil.which("ldid"), "needs Xcode and ldid")
class PatcherTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="zircon-test-"))
        build = cls.tmp / "fixture"
        subprocess.run(["zsh", str(FIXTURE / "build.sh"), str(build)], check=True, capture_output=True)
        home = cls.tmp / "home"
        subprocess.run([sys.executable, "-I", str(REPO / "tools" / "make_patch_profile.py"),
                        str(build / "original/Payload/Sample.app"), str(build / "patched/Payload/Sample.app"),
                        str(FIXTURE / "meta.json"), str(home / "profiles/sample/sample-1.0.patch.json")],
                       check=True, capture_output=True)
        cls.env = {**os.environ, "ZIRCON_HOME": str(home)}
        cls.no_engine = {**cls.env, "ZIRCON_NO_ENGINE": "1"}       # like Zircon Libraries before 0.0.4
        cls.supported = build / "Sample-1.0.ipa"
        cls.newer = build / "Sample-1.1.ipa"
        cls.auto = build / "Sample-1.2.ipa"
        cls.missing = build / "Sample-1.3.ipa"

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def zircon(self, *args, env=None):
        return subprocess.run([PYTHON, "-I", str(PATCHER), *map(str, args)], env=env or self.env,
                              capture_output=True, text=True)

    def events(self, result):
        return [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]

    def test_inspect_known_build(self):
        r = self.zircon("inspect", self.supported, "--json")
        self.assertEqual(r.returncode, 0, r.stderr)
        report = json.loads(r.stdout)
        self.assertTrue(report["supported"])
        self.assertEqual(report["profile_id"], "TEST-SAMPLE-1.0")
        self.assertEqual(report["status"], "Not tested")
        self.assertNotIn(str(self.tmp), report["summary"])

    def test_inspect_unknown_build(self):
        r = self.zircon("inspect", self.newer, "--json", env=self.no_engine)
        self.assertEqual(r.returncode, 4)
        report = json.loads(r.stdout)
        self.assertFalse(report["supported"])
        self.assertEqual(report["reason"], "This build uses nothing Zircon replaces.")

    def test_build_without_profile_is_patched_automatically(self):
        report = json.loads(self.zircon("inspect", self.auto, "--json", env=self.no_engine).stdout)
        self.assertTrue(report["supported"])
        self.assertEqual((report["mode"], report["components"]), ("auto", ["ZirconLibcxxCompat"]))
        out = self.tmp / "auto-out" / "Sample_ZIRCON.ipa"
        r = self.zircon("patch", self.auto, "-o", out, "--json", env=self.no_engine)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.events(r)[-1]["status"], "Not tested")
        with zipfile.ZipFile(out) as z:
            self.assertIsNone(z.testzip())
            z.extract("Payload/Sample.app/Sample", self.tmp / "auto-x")
        binary = self.tmp / "auto-x/Payload/Sample.app/Sample"
        bind = subprocess.run(["xcrun", "dyld_info", "-fixups", str(binary)], capture_output=True, text=True).stdout
        self.assertIn("ZirconLibcxxCompat/__ZNSt3__122__libcpp_verbose_abortEPKcz", bind.replace(" ", ""))
        sig = subprocess.run(["codesign", "-dv", str(binary)], capture_output=True, text=True).stderr
        self.assertIn("Identifier=Sample", sig)

    def test_universal_engine_patches_builds_without_profile(self):
        report = json.loads(self.zircon("inspect", self.auto, "--json").stdout)
        self.assertTrue(report["supported"])
        self.assertEqual(report["mode"], "universal")
        out = self.tmp / "universal-out" / "Sample_ZIRCON.ipa"
        r = self.zircon("patch", self.auto, "-o", out, "--json")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        done = self.events(r)[-1]
        self.assertEqual((done["event"], done["mode"]), ("finished", "universal"))
        self.assertEqual(done["universal"]["target_ios"], "16.1.2")
        self.assertEqual(done["universal"]["parameter_pack_types"], [])
        with zipfile.ZipFile(out) as z:
            self.assertIsNone(z.testzip())
            z.extract("Payload/Sample.app/Sample", self.tmp / "universal-x")
            self.assertTrue(any("ZirconLibcxxCompat.framework/ZirconLibcxxCompat" in n for n in z.namelist()))
        binary = self.tmp / "universal-x/Payload/Sample.app/Sample"
        # dyld_info refuses a __DATA_CONST without SG_READ_ONLY (cleared for iOS 16), so read the bind
        # with the engine's own chained-fixups reader.
        spec = importlib.util.spec_from_file_location("zircon_engine", REPO / "library/engine/zircon_engine.py")
        engine = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(engine)
        m = engine.MachO(binary, write=False)
        try:
            libs = [l["path"] for l in m.libs]
            imp = next(i for i in m.chained()["imports"] if i["name"] == "__ZNSt3__122__libcpp_verbose_abortEPKcz")
            self.assertTrue(libs[imp["ordinal"] - 1].endswith("ZirconLibcxxCompat.framework/ZirconLibcxxCompat"))
            self.assertFalse(m.segment("__DATA_CONST")["flags"] & engine.SG_READ_ONLY)
        finally:
            m.close()
        sig = subprocess.run(["codesign", "-dv", str(binary)], capture_output=True, text=True).stderr
        self.assertIn("Identifier=Sample", sig)

    def test_patch_writes_checked_copy_and_keeps_original(self):
        before = sha256(self.supported)
        out = self.tmp / "out" / "Sample_ZIRCON.ipa"
        r = self.zircon("patch", self.supported, "-o", out, "--json")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        events = self.events(r)
        self.assertEqual(events[-1]["event"], "finished")
        self.assertEqual([e["phase"] for e in events if e["event"] == "phase"][0], "Reading app")
        self.assertEqual(sha256(self.supported), before)
        with zipfile.ZipFile(out) as z:
            names = z.namelist()
            self.assertIn(b"ZIRCON-FIXTURE-PATCHED!", z.read("Payload/Sample.app/Sample"))
        self.assertTrue(any("ZirconLibcxxCompat.framework/ZirconLibcxxCompat" in n for n in names))
        self.assertEqual(sorted(p.name for p in out.parent.iterdir()), ["Sample_ZIRCON.ipa"])

        again = self.zircon("patch", self.supported, "-o", out)
        self.assertEqual(again.returncode, 2)
        self.assertEqual(self.zircon("patch", self.supported, "-o", out, "--replace").returncode, 0)

    def test_chosen_frameworks_replace_detection_and_check_can_be_skipped(self):
        report = json.loads(self.zircon("inspect", self.newer, "--json").stdout)
        names = [f["name"] for f in report["available"]]
        self.assertIn("ZirconLibcxxCompat", names)
        out = self.tmp / "manual" / "Sample_ZIRCON.ipa"
        r = self.zircon("patch", self.newer, "-o", out, "--json", "--no-check",
                        "--frameworks", "ZirconLibcxxCompat")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        events = self.events(r)
        self.assertEqual(events[-1]["mode"], "manual")
        # The copy is reported at the path given, not a resolved form (roothide prints /rootfs/... when resolving).
        self.assertEqual(events[-1]["output"], os.path.abspath(str(out)))
        self.assertNotIn("Checking copy", [e["phase"] for e in events if e["event"] == "phase"])
        with zipfile.ZipFile(out) as z:
            self.assertIsNone(z.testzip())
            self.assertTrue(any("ZirconLibcxxCompat.framework/" in n for n in z.namelist()))
        bad = self.zircon("patch", self.newer, "-o", self.tmp / "bad.ipa", "--frameworks", "NoSuchCompat")
        self.assertEqual(bad.returncode, 2)
        self.assertFalse((self.tmp / "bad.ipa").exists())

    def test_unknown_build_produces_no_file(self):
        out = self.tmp / "unsupported" / "Sample_ZIRCON.ipa"
        r = self.zircon("patch", self.newer, "-o", out, "--json", env=self.no_engine)
        self.assertEqual(r.returncode, 4)
        self.assertEqual(self.events(r)[-1]["event"], "failed")
        self.assertFalse(out.exists())

    def test_unreadable_archive(self):
        bad = self.tmp / "bad.ipa"
        bad.write_text("not a zip")
        r = self.zircon("patch", bad, "-o", self.tmp / "bad-out.ipa", "--json")
        self.assertEqual(r.returncode, 3)
        self.assertIn("couldn't read this archive", self.events(r)[-1]["text"])

    def test_patch_sends_debug_events(self):
        r = self.zircon("patch", self.auto, "-o", self.tmp / "debug-out" / "S.ipa", "--json")
        debug = [e["text"] for e in self.events(r) if e["event"] == "debug"]
        self.assertTrue(debug[0].startswith("zircon "), debug)
        self.assertTrue(any(t.startswith("sign Sample") for t in debug), debug)

    def test_unexpected_error_is_reported_with_traceback(self):
        home = self.tmp / "broken-home"
        (home / "profiles" / "x").mkdir(parents=True)
        (home / "profiles" / "x" / "x.patch.json").write_text("{broken")
        r = subprocess.run([PYTHON, "-I", str(PATCHER), "patch", str(self.auto), "-o", str(self.tmp / "e.ipa"),
                            "--json"], env={**os.environ, "ZIRCON_HOME": str(home)}, capture_output=True, text=True)
        self.assertEqual(r.returncode, 1)
        failed = self.events(r)[-1]
        self.assertEqual(failed["event"], "failed")
        self.assertIn("Unexpected error: JSONDecodeError", failed["text"])
        self.assertIn("Traceback", failed["traceback"])

    def test_every_event_carries_the_protocol_version(self):
        r = self.zircon("patch", self.auto, "-o", self.tmp / "proto-out" / "S.ipa", "--json")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        events = self.events(r)
        self.assertTrue(events)
        self.assertEqual({e.get("protocol") for e in events}, {1})
        self.assertEqual(json.loads(self.zircon("inspect", self.auto, "--json").stdout)["protocol"], 1)

    def test_imports_nothing_provides_refuse_the_app_unless_allowed(self):
        out = self.tmp / "missing-out" / "S.ipa"
        r = self.zircon("patch", self.missing, "-o", out, "--json")
        self.assertEqual(r.returncode, 4, r.stdout + r.stderr)
        failed = self.events(r)[-1]
        self.assertEqual(failed["event"], "failed")
        self.assertIn("_os_sync_wait_on_address", failed["symbols"])
        self.assertFalse(out.exists())
        self.assertEqual(sorted(p.name for p in out.parent.iterdir()) if out.parent.exists() else [], [])
        r = self.zircon("patch", self.missing, "-o", out, "--json", "--allow-missing")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        warnings = [e for e in self.events(r) if e["event"] == "warning"]
        self.assertTrue(any("_os_sync_wait_on_address" in e.get("symbols", []) for e in warnings), warnings)
        self.assertEqual(self.events(r)[-1]["universal"]["imports_without_provider"], 1)

    def test_copy_takes_a_new_bundle_id_and_icon(self):
        icons = self.tmp / "icons"
        icons.mkdir(exist_ok=True)
        for name, size in {"ZirconIcon60x60@2x.png": 120, "ZirconIcon60x60@3x.png": 180,
                           "ZirconIcon76x76@2x~ipad.png": 152, "ZirconIcon83.5x83.5@2x~ipad.png": 167}.items():
            (icons / name).write_bytes(b"\x89PNG\r\n\x1a\n" + b"\0\0\0\rIHDR" + struct.pack(">II", size, size))
        source = self.tmp / "with-extension.ipa"
        shutil.copy(self.auto, source)
        with zipfile.ZipFile(source, "a") as z:
            z.writestr("Payload/Sample.app/PlugIns/W.appex/Info.plist", plistlib.dumps(
                {"CFBundleIdentifier": "io.github.ra5i.zircon.sample.widget", "MinimumOSVersion": "15.0"}))
        out = self.tmp / "renamed.ipa"
        r = self.zircon("patch", source, "-o", out, "--bundle-id", "com.example.other", "--icon", icons)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        with zipfile.ZipFile(out) as z:
            info = plistlib.loads(z.read("Payload/Sample.app/Info.plist"))
            ext = plistlib.loads(z.read("Payload/Sample.app/PlugIns/W.appex/Info.plist"))
            self.assertIn("Payload/Sample.app/ZirconIcon60x60@3x.png", z.namelist())
        self.assertEqual(info["CFBundleIdentifier"], "com.example.other")
        self.assertEqual(ext["CFBundleIdentifier"], "com.example.other.widget")
        self.assertEqual(info["CFBundleIcons"]["CFBundlePrimaryIcon"], {"CFBundleIconFiles": ["ZirconIcon60x60"]})

    def test_a_bad_bundle_id_is_refused(self):
        r = self.zircon("patch", self.auto, "-o", self.tmp / "bad.ipa", "--bundle-id", "no spaces here")
        self.assertNotEqual(r.returncode, 0)
        self.assertFalse((self.tmp / "bad.ipa").exists())

    def test_a_zircon_copy_is_not_patched_again(self):
        first = self.tmp / "again" / "S.ipa"
        self.assertEqual(self.zircon("patch", self.auto, "-o", first).returncode, 0)
        report = json.loads(self.zircon("inspect", first, "--json").stdout)
        self.assertFalse(report["supported"])
        self.assertIn("already a Zircon copy", report["reason"])
        for extra in ([], ["--frameworks", "ZirconLibcxxCompat"]):
            r = self.zircon("patch", first, "-o", self.tmp / "again" / "S2.ipa", "--json", *extra)
            self.assertEqual(r.returncode, 4, r.stdout)
            self.assertFalse((self.tmp / "again" / "S2.ipa").exists())

    def test_archive_members_outside_the_app_are_refused(self):
        def variant(name, add):
            path = self.tmp / name
            shutil.copy(self.auto, path)
            with zipfile.ZipFile(path, "a") as z:
                add(z)
            return path

        def link(z, name, target):
            info = zipfile.ZipInfo(name)
            info.external_attr = 0o120755 << 16
            z.writestr(info, target)

        cases = {
            "dotdot.ipa": lambda z: z.writestr("Payload/Sample.app/../../evil", b"x"),
            "absolute.ipa": lambda z: z.writestr("/tmp/evil", b"x"),
            "link-abs.ipa": lambda z: link(z, "Payload/Sample.app/l", "/etc/passwd"),
            "link-up.ipa": lambda z: link(z, "Payload/Sample.app/l", "../../../x"),
        }
        for name, add in cases.items():
            r = self.zircon("inspect", variant(name, add), "--json")
            self.assertEqual(r.returncode, 3, (name, r.stdout, r.stderr))
        inside = variant("link-in.ipa", lambda z: link(z, "Payload/Sample.app/l", "Info.plist"))
        self.assertEqual(self.zircon("inspect", inside, "--json").returncode, 0)


class RedactTest(unittest.TestCase):
    def test_credentials_and_private_paths_are_redacted(self):
        from importlib.machinery import SourceFileLoader
        z = SourceFileLoader("zircon_patcher_rd", str(PATCHER)).load_module()
        cases = {
            "open /var/mobile/Containers/Data/Application/0A1B2C3D-0000-1111-2222-333344445555/Documents/G.ipa":
                "open <container>/Documents/G.ipa",
            "/private/var/mobile/Documents/x.ipa": "~/Documents/x.ipa",
            "/Users/someone/Downloads/a.ipa": "~/Downloads/a.ipa",
            "Authorization: Bearer abc.def": "Authorization: Bearer <redacted>",
            "token=XYZ&x=1": "token=<redacted>&x=1",
            'password="p w"': "password=<redacted>",
            "write to a.b@example.com": "write to <email>",
            "session expired at /var/jb/usr/bin/python3": "session expired at /var/jb/usr/bin/python3",
        }
        for text, want in cases.items():
            self.assertEqual(z.redact(text), want)


if __name__ == "__main__":
    unittest.main()


class FrameworkVersionTest(unittest.TestCase):
    """Zircon.app decodes each component's version as a string; a null would drop the finished event."""

    def test_every_component_reports_a_version_string(self):
        from importlib.machinery import SourceFileLoader
        z = SourceFileLoader("zircon_patcher_fv", str(PATCHER)).load_module()
        found = 0
        for name, _lib, _symbols in z.AUTO:
            try:
                path = z.framework_dir(name)
            except z.Stop:
                continue
            found += 1
            version = z.framework_version(path)
            self.assertIsInstance(version, str, name)
            self.assertTrue(version, name)
        if not found:
            self.skipTest("no built frameworks")


class ExportTrieTest(unittest.TestCase):
    def test_every_framework_export_list_is_read(self):
        from importlib.machinery import SourceFileLoader
        z = SourceFileLoader("zircon_patcher_ex", str(PATCHER)).load_module()
        names = z.available_frameworks()
        if not names or not shutil.which("xcrun"):
            self.skipTest("no built frameworks")
        for name in names:
            binary = z.framework_dir(name) / name
            out = subprocess.run(["xcrun", "dyld_info", "-exports", str(binary)], capture_output=True, text=True).stdout
            expected = {line.split()[1] for line in out.splitlines() if line.strip().startswith("0x")}
            self.assertEqual(z.export_names(binary.read_bytes()), expected, name)


class NewerExtensions(unittest.TestCase):
    def test_extensions_needing_a_newer_ios_are_listed(self):
        import io
        import plistlib
        from importlib.machinery import SourceFileLoader
        z = SourceFileLoader("zircon_patcher_ne", str(PATCHER)).load_module()
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as f:
            f.writestr("Payload/A.app/Info.plist", plistlib.dumps({"MinimumOSVersion": "16.0"}))
            f.writestr("Payload/A.app/PlugIns/W.appex/Info.plist", plistlib.dumps({"MinimumOSVersion": "17.0"}))
            f.writestr("Payload/A.app/PlugIns/S.appex/Info.plist", plistlib.dumps({"MinimumOSVersion": "16.0"}))
            f.writestr("Payload/A.app/Extensions/M.appex/Info.plist", plistlib.dumps({"MinimumOSVersion": "26.1"}))
        with zipfile.ZipFile(buf) as f:
            got = z.newer_extensions(f, "Payload/A.app", "16.0")
        self.assertEqual([e["path"] for e in got], ["Extensions/M.appex", "PlugIns/W.appex"])
        self.assertEqual(z.os_tuple("16.10") > z.os_tuple("16.9"), True)
