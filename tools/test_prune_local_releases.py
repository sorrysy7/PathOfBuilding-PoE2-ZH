"""Only synthetic, private, disposable releases are used in these tests."""
from contextlib import redirect_stdout
import hashlib
import io
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from prune_local_releases import APP, SUMS, prune


def release(root, version):
    folder = root / ("PoB2-ZH-" + version)
    app = folder / APP
    plist = app / "Contents/Info.plist"
    plist.parent.mkdir(parents=True)
    plist.write_bytes(plistlib.dumps({"CFBundleShortVersionString": version}))
    installers = folder / "Installers"
    installers.mkdir()
    for target in ("macOS-arm64", "Windows-x64"):
        with ZipFile(folder / f"{folder.name}-{target}.zip", "w") as z:
            z.write(plist, plist.relative_to(folder))
        (installers / f"PoB2-ZH-{target}.zip").write_bytes(b"installer")
    for base in (installers, folder):
        (base / SUMS).write_text("".join(
            f"{hashlib.sha256(f.read_bytes()).hexdigest()}  {f.relative_to(base).as_posix()}\n"
            for f in base.rglob("*.zip")), encoding="ascii")
    return folder


class RetentionTest(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve() / "releases"
        self.versions = [release(self.root, "1." + v) for v in ("9.0", "9.1", "10.0", "10.1")]
        stream = redirect_stdout(io.StringIO())
        stream.__enter__()
        self.addCleanup(stream.__exit__, None, None, None)

    def test_numeric_sort_preview_and_apply(self):
        for name in ("PoB2-ZH-0.2.0-preview", "PoB2-ZH-1.0.0-old", "Backups", "Other-0.1.0"):
            (self.root / name).mkdir()
        self.assertEqual(prune(self.root), 0)
        self.assertEqual(len(list(self.root.iterdir())), 8)
        self.assertEqual(prune(self.root, True), 0)
        self.assertFalse(self.versions[0].exists())
        self.assertTrue(all(f.exists() for f in self.versions[1:]))
        self.assertEqual(prune(self.root, True), 0)
        self.assertEqual(len(list(self.root.iterdir())), 7)

    def test_unknown_data_damaged_app_and_bad_checksum(self):
        for i, sub in enumerate(("Builds/player.xml", "视频/tutorial.mp4", APP + "/extra",
                                 "Installers/backup.dat", APP + "/Contents/Info.plist",
                                 "PoB2-ZH-1.5.0-Windows-x64.zip")):
            folder = release(self.root, f"1.{i}.0")
            f = folder / sub
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_bytes(b"user data")
        self.assertEqual(prune(self.root, True), 6)
        self.assertEqual(len(list(self.root.iterdir())), 9)

    def test_incomplete_new_release_never_replaces_good_version(self):
        (self.versions[-1] / SUMS).unlink()
        self.assertEqual(prune(self.root, True), 1)
        self.assertTrue(all(f.exists() for f in self.versions))

    def test_refuse_links_and_wrong_root(self):
        if not hasattr(Path, "symlink_to"):
            self.skipTest("symlinks unavailable")
        try:
            (self.root / "PoB2-ZH-0.1.1").symlink_to(self.versions[1], target_is_directory=True)
        except OSError:
            self.skipTest("symlinks unavailable")
        (self.versions[0] / "使用说明.md").symlink_to(self.versions[1] / SUMS)
        self.assertEqual(prune(self.root, True), 2)
        self.assertTrue(all(f.exists() for f in self.versions))
        with self.assertRaises(ValueError):
            prune(self.root.parent, True)


if __name__ == "__main__":
    unittest.main()
