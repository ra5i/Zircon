"""Swift 6 `Failure` witnesses (library/engine/zircon_engine.py, step 1b; core/zircon/failure_witness.py).

The name parser is tested on its own. The planner and writer are tested on the real fixture
(tests/fixtures/failure), compiled here for the iOS 18 simulator when Xcode is available: its four
conformances must be marked with the right kind and protocol, nothing else may change, and marking
again must change nothing. The fixture's run on the iOS 16 simulator (FIXTURE OK) is the runtime test;
see tests/fixtures/failure/build.sh.
"""
import importlib.util
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("zircon_engine", ROOT / "library" / "engine" / "zircon_engine.py")
E = importlib.util.module_from_spec(spec)
spec.loader.exec_module(E)
SEQUENCE, ITERATOR = 0, 1


class FailureParamTest(unittest.TestCase):
    def test_generic_parameter_names(self):
        cases = {
            b"7FailureSciQz": (0, SEQUENCE), b"7FailureScIQz": (0, ITERATOR), b"7FailureSciQyz": (0, SEQUENCE),
            b"7FailureScIQy_": (1, ITERATOR), b"7FailureSciQy0_": (2, SEQUENCE), b"7FailureSciQy12_": (14, SEQUENCE),
        }
        for name, want in cases.items():
            self.assertEqual(E._failure_param(name), want, name)

    def test_other_names_are_not_parameters(self):
        for name in (b"7FailureSciQy01_", b"7FailureQz", b"s5NeverO", b"7FailureSciQzSg", b"x"):
            self.assertIsNone(E._failure_param(name), name)


def have_xcode() -> bool:
    return bool(shutil.which("xcrun")) and subprocess.run(
        ["xcrun", "-sdk", "iphonesimulator", "--find", "swiftc"], capture_output=True).returncode == 0


@unittest.skipUnless(have_xcode(), "needs Xcode to compile the fixture")
class FixtureTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        out = Path(cls.tmp.name) / "fx"
        subprocess.run(["zsh", str(ROOT / "tests/fixtures/failure/build.sh"), str(out)], check=True, capture_output=True)
        cls.binary = out / "Fixture.app" / "Fixture"

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def mark(self, src: Path, dst: Path) -> list[dict]:
        dst.write_bytes(src.read_bytes())
        m = E.MachO(dst)
        try:
            plan = E.plan_failure_witnesses(m)
            lo, hi = E.text_padding(m)
            changed = E.write_failure_witnesses(m, plan, lo, hi)
            m.m.flush()
        finally:
            m.close()
        E.only_these_changed(src, dst, changed)
        return plan

    def test_plan_marks_every_failure_witness(self):
        m = E.MachO(self.binary, write=False)
        try:
            self.assertTrue(E.imports_failure(m))
            plan = E.plan_failure_witnesses(m)
        finally:
            m.close()
        got = sorted((w["kind"], w["protocol"], w["param"]) for w in plan)
        # Typed: AsyncSequence and Typed.AsyncIterator: AsyncIteratorProtocol name MyErr; Wrap and
        # Wrap.AsyncIterator name Base.Failure, Base being an AsyncSequence in both.
        self.assertEqual(got, [(E.W_NAME, SEQUENCE, 0), (E.W_NAME, ITERATOR, 0),
                               (E.W_PARAM, SEQUENCE, 0), (E.W_PARAM, SEQUENCE, 0)])

    def test_records_point_back_at_the_names_and_marking_is_idempotent(self):
        d = Path(self.tmp.name)
        plan = self.mark(self.binary, d / "once")
        self.assertEqual(len(plan), 4)
        m = E.MachO(d / "once", write=False)
        try:
            for w in plan:
                rec = w["entry"] + 4 + m.i32(w["entry"] + 4)
                raw = bytes(m.m[m.off(rec):m.off(rec) + E.FAILURE_RECORD])
                self.assertEqual(raw[:8], E.FAILURE_MAGIC)
                kind, proto, _r0, _r1, param, _r2, name, length = struct.unpack_from("<BBBBHHiI", raw, 8)
                self.assertEqual((kind, proto, param, length), (w["kind"], w["protocol"], w["param"], w["length"]))
                self.assertEqual(rec + 16 + name, w["name"])
        finally:
            m.close()
        self.assertEqual(self.mark(d / "once", d / "twice"), [])
        self.assertEqual((d / "once").read_bytes(), (d / "twice").read_bytes())


if __name__ == "__main__":
    unittest.main()
