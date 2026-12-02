import json
import pathlib
import subprocess
import tempfile
import unittest

import yaml


ROOT = pathlib.Path(__file__).resolve().parents[2]
TEMPLATE = ROOT / "templates/linstor-controller/servicemonitor.yaml"
ERROR_METRIC = "linstor_error_reports_count"


class LinstorServiceMonitorTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        (self.root / "templates").mkdir()
        (self.root / "Chart.yaml").write_text("apiVersion: v2\nname: sds-replicated-volume\nversion: 0.1.0\n")
        (self.root / "templates/monitor.yaml").write_text(TEMPLATE.read_text())
        (self.root / "templates/_helpers.tpl").write_text(
            '{{- define "helm_lib_module_labels" -}}{{- end -}}\n'
            '{{- define "helm_lib_api_version_exists" -}}true{{- end -}}\n'
        )

    def render(self, new_control_plane=False):
        values = {"sdsReplicatedVolume": {"internal": {"newControlPlane": new_control_plane}}}
        result = subprocess.run(["helm", "template", "test", str(self.root), "--values", "-"],
                                input=json.dumps(values), text=True, capture_output=True, check=True)
        return [doc for doc in yaml.safe_load_all(result.stdout) if doc]

    def test_fast_and_error_report_scrapes_have_separate_series(self):
        monitor = self.render()[0]
        fast, reports = monitor["spec"]["endpoints"]
        self.assertEqual(fast["params"]["error_reports"], ["false"])
        self.assertEqual(reports["params"], {"error_reports": ["true"], "resource": ["false"], "storage_pools": ["false"]})
        self.assertEqual((reports["interval"], reports["scrapeTimeout"]), ("1m", "15s"))
        for endpoint, action, job in ((fast, "drop", "linstor-controller"), (reports, "keep", "linstor-error-reports")):
            with self.subTest(job=job):
                self.assertEqual(endpoint["metricRelabelings"], [{"sourceLabels": ["__name__"], "regex": ERROR_METRIC, "action": action}])
                self.assertEqual(endpoint["bearerTokenSecret"], {"name": "prometheus-token", "key": "token"})
                self.assertTrue(endpoint["tlsConfig"]["insecureSkipVerify"])
                self.assertIn({"targetLabel": "job", "replacement": job}, endpoint["relabelings"])

    def test_new_control_plane_does_not_render_linstor_monitor(self):
        self.assertEqual(self.render(new_control_plane=True), [])


if __name__ == "__main__":
    unittest.main()
