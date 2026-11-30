import importlib.util
import unittest
from pathlib import Path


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


if __name__ == "__main__":
    unittest.main()
