import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
HELM = shutil.which("helm")
PLATFORM_REGISTRY = "registry.example.test/deckhouse/ce"
FORK_REGISTRY = "registry.example.test/custom"
IMAGE_DIGEST = "sha256:" + "a" * 64


@unittest.skipUnless(HELM, "helm is required")
class HelmHotfixTest(unittest.TestCase):
    def test_cleaner_config_and_platform_image_with_fork_registry(self):
        with tempfile.TemporaryDirectory() as directory:
            chart = Path(directory)
            (chart / "templates/linstor-node").mkdir(parents=True)
            (chart / "files").mkdir()
            (chart / "Chart.yaml").write_text("apiVersion: v2\nname: sds-replicated-volume\nversion: 0.1.0\n")
            values = {
                "global": {
                    "modulesImages": {
                        "registry": {"base": PLATFORM_REGISTRY},
                        "digests": {"sdsReplicatedVolume": {"linstorServer": IMAGE_DIGEST}},
                    },
                },
                "sdsReplicatedVolume": {
                    "internal": {"newControlPlane": False},
                    "registry": {"base": FORK_REGISTRY},
                },
            }
            (chart / "values.yaml").write_text(json.dumps(values))
            shutil.copy(ROOT / "templates/_agentek-module-image.tpl", chart / "templates")
            shutil.copy(ROOT / "templates/linstor-node/configmap-agentek-cleaner.yaml", chart / "templates/linstor-node")
            shutil.copy(ROOT / "files/linstor-cleaner.py", chart / "files")
            (chart / "templates/_labels.tpl").write_text('{{- define "helm_lib_module_labels" -}}\nlabels: {}\n{{- end -}}\n')
            (chart / "templates/image.yaml").write_text(
                'apiVersion: v1\nkind: Pod\nmetadata:\n  name: probe\n'
                'spec:\n  containers:\n    - name: test\n'
                '      image: {{ include "agentek_sds_module_image" (list . "linstorServer") }}\n'
            )
            result = subprocess.run([HELM, "template", "probe", str(chart)], capture_output=True, text=True, check=True)
            resources = {obj["kind"]: obj for obj in yaml.safe_load_all(result.stdout) if obj}
            self.assertEqual(
                resources["Pod"]["spec"]["containers"][0]["image"],
                f"{PLATFORM_REGISTRY}/modules/sds-replicated-volume@{IMAGE_DIGEST}",
            )
            self.assertEqual(
                resources["ConfigMap"]["data"]["cleaner.py"],
                (ROOT / "files/linstor-cleaner.py").read_text(),
            )


if __name__ == "__main__":
    unittest.main()
