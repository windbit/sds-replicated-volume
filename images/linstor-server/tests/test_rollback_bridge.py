import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
BASE_REVISION = "8484788effb0d0260a6f226dac3d6b719cb98ea8"
DAEMONSET = "templates/linstor-node/daemonset.yaml"
BRIDGE_PATCH = "agentek/rollback-bridge/daemonset.patch"
ORIGINAL_STRATEGY = "  updateStrategy:\n    rollingUpdate:\n      maxSurge: 0\n      maxUnavailable: 100%\n    type: RollingUpdate\n"
BRIDGE_STRATEGY = "  updateStrategy:\n    type: OnDelete\n"


class RollbackBridgeTest(unittest.TestCase):
    def test_daemonset_matches_original_except_image_resolver_and_rollout_strategy(self):
        original = subprocess.run(
            ["git", "show", f"{BASE_REVISION}:{DAEMONSET}"],
            cwd=ROOT, check=True, capture_output=True, text=True,
        ).stdout
        self.assertEqual(original.count(ORIGINAL_STRATEGY), 1)
        expected = original.replace('include "helm_lib_module_image"', 'include "agentek_sds_module_image"')
        expected = expected.replace(ORIGINAL_STRATEGY, BRIDGE_STRATEGY)
        with tempfile.TemporaryDirectory() as directory:
            result = Path(directory) / DAEMONSET
            result.parent.mkdir(parents=True)
            result.write_text((ROOT / DAEMONSET).read_text())
            subprocess.run(
                ["patch", "--batch", "--forward", "--directory", directory, "-p1", "--input", str(ROOT / BRIDGE_PATCH)],
                check=True, capture_output=True, text=True,
            )
            self.assertEqual(result.read_text(), expected)

    def test_hotfix_configmap_remains_available_to_existing_pods(self):
        configmap = ROOT / "templates/linstor-node/configmap-agentek-cleaner.yaml"
        self.assertTrue(configmap.is_file())
        self.assertTrue((ROOT / "files/linstor-cleaner.py").is_file())
        self.assertIn("/opt/linstor-cleaner/cleaner.py", (ROOT / DAEMONSET).read_text())


if __name__ == "__main__":
    unittest.main()
