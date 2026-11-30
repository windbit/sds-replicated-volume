import importlib.util
import json
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("release_version", ROOT / "agentek/validate-release-version.py")
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class ReleaseVersionTest(unittest.TestCase):
    def test_only_plain_semver_is_accepted(self):
        self.assertEqual(MODULE.validate_version({"version": "v0.9.916"}), "v0.9.916")
        for version in ("v0.9.16-agentek.1", "v0.9.16+agentek", "0.9.16", "v0.09.16", "v0.9", 3, None):
            with self.subTest(version=version), self.assertRaises(ValueError):
                MODULE.validate_version({"version": version})

    def test_hotfix_and_rollback_release_metadata_match_and_are_ordered(self):
        versions = []
        for directory in ("agentek/release", "agentek/release-rollback"):
            path = ROOT / directory
            version = MODULE.validate_version(json.loads((path / "version.json").read_text()))
            changelog = yaml.safe_load((path / "changelog.yaml").read_text())
            self.assertEqual(changelog["version"], version[1:])
            self.assertEqual(changelog["module"], "sds-replicated-volume")
            versions.append(tuple(map(int, version[1:].split("."))))
        self.assertLess(versions[0], versions[1])


if __name__ == "__main__":
    unittest.main()
