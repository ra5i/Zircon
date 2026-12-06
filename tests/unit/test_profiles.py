"""Profiles, findings and component metadata must validate and agree with each other."""
import glob
import json
import sys
import unittest
from pathlib import Path

import jsonschema

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "core"))


def load(p):
    return json.loads(Path(p).read_text())


class T(unittest.TestCase):
    def setUp(self):
        self.profiles = {p: load(p) for p in glob.glob(str(REPO / "profiles/*/*.json"))
                         if not p.endswith(".patch.json")}
        self.patch_profiles = {p: load(p) for p in glob.glob(str(REPO / "profiles/*/*.patch.json"))}
        self.components = {load(p)["id"]: load(p) for p in glob.glob(str(REPO / "library/adapters/*/component.json"))}

    def test_profiles_validate(self):
        schema = load(REPO / "schemas/profile.schema.json")
        self.assertTrue(self.profiles)
        for p, v in self.profiles.items():
            with self.subTest(profile=p):
                jsonschema.validate(v, schema)
                self.assertEqual(Path(p).stem, v["id"])

    def test_findings_validate(self):
        schema = load(REPO / "schemas/finding.schema.json")
        for p in glob.glob(str(REPO / "profiles/*/findings/*.json")):
            with self.subTest(finding=p):
                jsonschema.validate(load(p), schema)

    def test_required_components_exist_with_matching_version(self):
        for p, v in self.profiles.items():
            for c in v["requires"]["components"]:
                with self.subTest(profile=p, component=c["id"]):
                    self.assertIn(c["id"], self.components)
                    self.assertEqual(self.components[c["id"]]["version"], c["version"])

    def test_retarget_targets_name_a_required_component(self):
        for p, v in self.profiles.items():
            names = {self.components[c["id"]]["name"] for c in v["requires"]["components"]}
            for t in v["transformations"]:
                if t["kind"] == "retarget-imports":
                    with self.subTest(profile=p, to=t["to_install_name"]):
                        self.assertTrue(t["symbols"])
                        self.assertIn(t["to_install_name"].split("/")[-1], names)

    def test_no_profile_claims_validated_without_device_pass(self):
        for p, v in self.profiles.items():
            if v["state"] == "validated":
                with self.subTest(profile=p):
                    self.assertTrue(any(e["result"] == "PASS" and "device" in e["test"] for e in v["evidence"]))


    def test_patch_profiles_validate(self):
        schema = load(REPO / "schemas/patch-profile.schema.json")
        for p, v in self.patch_profiles.items():
            with self.subTest(profile=p):
                jsonschema.validate(v, schema)
                declared = "".join(Path(c).read_text() for c in glob.glob(str(REPO / "library/adapters/*/component.json")))
                for name in v["frameworks"]:
                    self.assertIn(f'"{name}', declared, f"{name} is not a library component")


if __name__ == "__main__":
    unittest.main()
