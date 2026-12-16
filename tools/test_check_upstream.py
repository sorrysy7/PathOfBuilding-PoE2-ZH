"""Offline tests. All ZIPs and upstream release metadata are synthetic."""
import hashlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import check_upstream as check


def archive(path, version, **entries):
    with ZipFile(path, "w") as z:
        z.writestr("manifest.xml", f'<PoBVersion><Version number="{version}"/></PoBVersion>')
        for name, body in entries.items():
            z.writestr(name, body)
    return path


class UpstreamTests(unittest.TestCase):
    def test_project_pins_the_native_modifier_cache(self):
        _, spec = check.config(Path(__file__).resolve().parents[1] / "compatibility.json")
        self.assertIn("Data/ModCache.lua", spec["files"])

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        self.files = {"Launch.lua": "start()", "Modules/CalcOffence.lua": "return 1",
                      "Classes/Tooltip.lua": 'label = "Original Label"'}
        self.base = archive(self.dir/"base.zip", "0.26.0", **self.files)
        self.sha = check.sha256(self.base)
        self.manifest = {"schema": 1, "stable": "0.26.0", "versions": {"0.26.0": {
            "status": "stable", "sha256": self.sha, "plugin": "1.0.0",
            "files": {k: hashlib.sha256(v.encode()).hexdigest()
                      for k, v in self.files.items() if not k.startswith("Modules/")}}}}
        path = self.dir/"compatibility.json"
        path.write_text(json.dumps(self.manifest))
        self.pin = check.config(path)
        self.asset = {"name": check.ASSET, "state": "uploaded", "browser_download_url": check.asset_url("0.26.0"),
                      "size": self.base.stat().st_size, "digest": "sha256:" + self.sha}
        self.info = {"tag_name": "v0.26.0", "prerelease": False, "draft": False, "assets": [self.asset]}

    def test_exact_baseline_and_corrupt_guard(self):
        self.assertEqual(check.compare(self.base, self.base, self.pin)[2], "stable")
        self.pin[1]["files"]["Launch.lua"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "适配文件"):
            check.compare(self.base, self.base, self.pin)
        with self.assertRaisesRegex(ValueError, "发布摘要"):
            check.compare(self.base, self.base, self.pin, ("0.26.0", "0" * 64))

    def test_change_review_only(self):
        self.files.update({"Launch.lua": "different()", "Modules/CalcOffence.lua": "return 2",
                           "Data/Skills/act_str.lua": "return {}",
                           "Classes/Tooltip.lua": 'label = "New Label"',
                           "Data/Gems.lua": 'name = "An Example"\nicon = "Ignored Art"',
                           "Modules/CalcNew.lua": 'error("Never executed")'})
        candidate = archive(self.dir/"new.zip", "0.27.0", **self.files)
        result = check.compare(self.base, candidate, self.pin)
        summary, latest = check.report(self.pin, result)
        self.assertEqual(json.loads(latest), {"version": "0.27.0", "digest": check.sha256(candidate),
                                              "status": "needs-review"})
        self.assertIn("Classes/Tooltip.lua", summary)
        self.assertIn("Launch.lua", summary)
        self.assertIn("Modules/CalcOffence.lua", summary)
        self.assertIn("Modules/CalcNew.lua", summary)
        self.assertIn("Data/Skills/act_str.lua", summary)
        self.assertTrue({"New Label", "An Example"} <= result[4])
        self.assertNotIn("Ignored Art", result[4])
        self.assertNotIn("New Label", summary)
        self.assertNotIn("Never executed", summary)
        with self.assertRaisesRegex(ValueError, "标签"):
            check.compare(self.base, candidate, self.pin, ("0.28.0", check.sha256(candidate)))

    def test_deleted_adapters_and_rollback(self):
        for version in ("0.26.0", "0.9.0"):
            candidate = archive(self.dir/"old.zip", version)
            result = check.compare(self.base, candidate, self.pin)
            self.assertEqual(result[2], "blocked")
            self.assertIn("Classes/Tooltip.lua", check.report(self.pin, result)[0])

    def test_no_remote_zip_if_unchanged_or_replaced(self):
        for digest, expected in ((self.sha, "stable"), ("1"*64, "blocked")):
            self.asset["digest"] = "sha256:" + digest
            with patch.object(check, "request", return_value=io.BytesIO(json.dumps(self.info).encode())) as req:
                self.assertEqual(check.online(self.pin)[2], expected)
                req.assert_called_once_with(check.LATEST)

    def test_latest_release_restrictions(self):
        for info in (dict(self.info, draft=True), dict(self.info, prerelease=True),
                     dict(self.info, tag_name="v0.26.0-rc1"), dict(self.info, assets=[]),
                     dict(self.info, assets=[self.asset, self.asset])):
            with self.assertRaises(ValueError):
                check.release(info)
        for key, value in (("browser_download_url", "https://example.invalid/file.zip"),
                           ("state", "new"), ("digest", None), ("size", 10**12)):
            with self.assertRaises(ValueError):
                check.release(dict(self.info, assets=[dict(self.asset, **{key: value})]))

    def test_reject_unsafe_archives(self):
        for path in ("../ignored", "launch.lua", "letter\nname", "/bin", "A\\B"):
            candidate = archive(self.dir/"bad.zip", "0.27.0", **self.files, **{path: "bad"})
            with self.assertRaises(ValueError):
                check.snapshot(candidate)
        candidate = archive(self.dir/"bad.zip", "0.27.0-invalid")
        with self.assertRaises(ValueError):
            check.snapshot(candidate)

    def test_fresh_version_download(self):
        candidate = archive(self.dir/"fresh.zip", "0.26.1", **self.files)
        self.asset.update({"size": candidate.stat().st_size, "digest": "sha256:" + check.sha256(candidate),
                           "browser_download_url": check.asset_url("0.26.1")})
        self.info.update(tag_name="v0.26.1")
        responses = {check.LATEST: json.dumps(self.info).encode(), check.asset_url("0.26.0"): self.base.read_bytes(),
                     check.asset_url("0.26.1"): candidate.read_bytes()}
        with patch.object(check, "request", side_effect=lambda url: io.BytesIO(responses[url])):
            self.assertEqual(check.online(self.pin)[2], "needs-review")
            responses[check.asset_url("0.26.1")] = b"truncated"
            with self.assertRaises(ValueError):
                check.online(self.pin)


if __name__ == "__main__":
    unittest.main()
