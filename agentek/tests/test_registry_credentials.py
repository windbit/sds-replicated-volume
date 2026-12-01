import base64
import json
import pathlib
import subprocess
import tempfile
import unittest

import yaml


ROOT = pathlib.Path(__file__).resolve().parents[2]
TEMPLATE = ROOT / "templates/registry-secret.yaml"
PLATFORM = "registry.deckhouse.ru"
FORK = "registry.agentek.dev"


def encoded(value):
    return base64.b64encode(json.dumps(value).encode()).decode()


class RegistryCredentialsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = pathlib.Path(self.tmp.name)
        (root / "templates").mkdir()
        (root / "Chart.yaml").write_text("apiVersion: v2\nname: sds-replicated-volume\nversion: 0.1.0\n")
        (root / "templates/secret.yaml").write_text(TEMPLATE.read_text())
        (root / "templates/_helpers.tpl").write_text('{{- define "helm_lib_module_labels" -}}{{- end -}}\n')
        self.root = root

    def render(self, platform, source):
        values = {
            "global": {"enabledModules": [], "modulesImages": {"registry": {"dockercfg": encoded(platform)}}},
            "sdsReplicatedVolume": {"registry": {"dockercfg": source}},
        }
        return subprocess.run(
            ["helm", "template", "test", str(self.root), "--values", "-"],
            input=json.dumps(values), text=True, capture_output=True, check=False,
        )

    def test_platform_and_fork_credentials_are_merged(self):
        platform = {"auths": {PLATFORM: {"auth": "platform"}}, "HttpHeaders": {"X-Test": "kept"}}
        source = {"auths": {FORK: {"auth": "fork"}, PLATFORM: {"auth": "other"}}}
        result = self.render(platform, encoded(source))
        self.assertEqual(result.returncode, 0, result.stderr)
        docs = list(yaml.safe_load_all(result.stdout))
        secret = next(x for x in docs if x["metadata"]["name"] == "sds-replicated-volume-module-registry")
        config = json.loads(base64.b64decode(secret["data"][".dockerconfigjson"]))
        self.assertEqual(config["auths"], {PLATFORM: {"auth": "platform"}, FORK: {"auth": "fork"}})
        self.assertEqual(config["HttpHeaders"], platform["HttpHeaders"])

    def test_absent_source_falls_back_to_platform(self):
        platform = {"auths": {PLATFORM: {"auth": "platform"}}}
        result = self.render(platform, "")
        self.assertEqual(result.returncode, 0, result.stderr)
        docs = list(yaml.safe_load_all(result.stdout))
        secret = next(x for x in docs if x["metadata"]["name"] == "sds-replicated-volume-module-registry")
        self.assertEqual(json.loads(base64.b64decode(secret["data"][".dockerconfigjson"])), platform)

    def test_invalid_source_fails_rendering(self):
        result = self.render({"auths": {PLATFORM: {"auth": "platform"}}}, "not-base64")
        self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
