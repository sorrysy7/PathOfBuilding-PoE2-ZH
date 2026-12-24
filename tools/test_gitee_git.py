"""Isolated file-protocol fixtures. No network or account is used."""
import contextlib
import io
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import gitee_git as mirror


def git(repo, *args):
    env = dict(PATH=os.defpath, HOME=str(repo), GIT_CONFIG_GLOBAL=os.devnull,
               GIT_CONFIG_NOSYSTEM="1", GIT_ALLOW_PROTOCOL="file")
    result = subprocess.run(["git", "-c", "user.name=fixture", "-c",
                             "user.email=test@example.invalid", *args],
                            cwd=repo, env=env, stdin=subprocess.DEVNULL,
                            capture_output=True, check=True, text=True)
    return result.stdout.strip()


class MirrorTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.source, self.target = root / "source", root / "target"
        for repo in self.source, self.target:
            repo.mkdir()
            git(repo, "init", "--bare", "--quiet")
        self.initial = self.commit(self.source, "initial")
        for ref in mirror.HEADS:
            git(self.source, "update-ref", ref, self.initial)
        git(self.source, "push", str(self.target), *mirror.HEADS)
        self.tag = "refs/tags/v1.7.1"
        git(self.source, "tag", "-a", "v1.7.1", "-m", "release", self.initial)
        self.new = self.commit(self.source, "next")
        git(self.source, "update-ref", mirror.HEADS[0], self.new)
        settings = patch.multiple(mirror, SOURCE=str(self.source), TARGET=str(self.target),
                                  _PROTOCOL="file")
        settings.start()
        self.addCleanup(settings.stop)

    def commit(self, repo, msg):
        tree = git(repo, "mktree") if msg == "initial" else git(repo, "rev-parse", self.initial+"^{tree}")
        parents = [] if msg == "initial" else ["-p", self.initial]
        return git(repo, "commit-tree", tree, *parents, "-m", msg)

    def test_dry_run_then_sync_and_repeat(self):
        for name in ("preview", "v2.0.0-rc1", "v0.26.0-zh.1"):
            git(self.source, "tag", name, self.initial)
        git(self.source, "update-ref", "refs/heads/unpublished", self.new)
        git(self.target, "update-ref", "refs/heads/extra", self.initial)
        git(self.target, "tag", "v0.1.0", self.initial)
        for ref in mirror.HEADS[1:]:
            git(self.source, "update-ref", ref, self.new)
        before = git(self.target, "show-ref")
        with contextlib.redirect_stdout(io.StringIO()) as log:
            expected = mirror.sync_refs("", dry_run=True)
            self.assertEqual(before, git(self.target, "show-ref"))
            self.assertEqual(expected, mirror.sync_refs("dummy-test"))
            self.assertEqual(expected, mirror.sync_refs(""))  # No push when up to date.
        self.assertNotIn("dummy-test", log.getvalue())
        self.assertEqual(set(expected), {*mirror.HEADS, self.tag, "refs/tags/v0.26.0-zh.1"})
        self.assertEqual(expected[self.tag], git(self.source, "rev-parse", self.tag))
        self.assertNotEqual(self.initial, expected[self.tag])
        for ref, oid in expected.items():
            self.assertEqual(oid, git(self.target, "rev-parse", ref))
        self.assertEqual(self.initial, git(self.target, "rev-parse", "refs/heads/extra"))
        self.assertEqual(self.initial, git(self.target, "rev-parse", "v0.1.0"))
        self.assertNotIn("preview", git(self.target, "show-ref"))
        self.assertNotIn("rc1", git(self.target, "show-ref"))
        self.assertNotIn("unpublished", git(self.target, "show-ref"))

    def refused(self, reason, token="dummy-test"):
        before = git(self.target, "show-ref")
        with self.assertRaisesRegex(RuntimeError, reason):
            mirror.sync_refs(token)
        self.assertEqual(before, git(self.target, "show-ref"))

    def test_engine_branch_is_optional_and_mirrored_when_published(self):
        branch = "refs/heads/engine-updates"
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertNotIn(branch, mirror.sync_refs("", dry_run=True))
            git(self.source, "update-ref", branch, self.new)
            self.assertEqual(mirror.sync_refs("dummy-test")[branch], self.new)
        self.assertEqual(git(self.target, "rev-parse", branch), self.new)

    def test_divergent_branch(self):
        git(self.target, "update-ref", mirror.HEADS[0], self.commit(self.target, "independent"))
        self.refused("无法快进")

    def test_existing_tag_is_immutable(self):
        git(self.target, "tag", "v1.7.1", self.initial)
        self.refused("同名")

    def test_incomplete_source(self):
        git(self.source, "update-ref", "-d", mirror.HEADS[-1])
        self.refused("缺少正式分支")

    def test_no_password(self):
        self.refused("凭据", "")

    def test_verification_checks_remote_again(self):
        before = mirror._git

        def stub(root, *args, **kwargs):
            if args[0] == "push":
                return ""  # Server claims success without changing refs.
            return before(root, *args, **kwargs)

        with patch.object(mirror, "_git", side_effect=stub):
            self.refused("公开引用")

    def test_credentials_scoped_to_push_only(self):
        run = subprocess.run
        seen = []

        def intercept(cmd, *, env, **kwargs):
            self.assertNotIn("GITEE_TOKEN", env)
            self.assertNotIn("GIT_TRACE", env)
            self.assertNotIn("dummy-test", repr(cmd))
            self.assertIn("credential.helper=", cmd)
            self.assertIn("http.followRedirects=false", cmd)
            if "push" in cmd:
                helper = Path(env["GIT_ASKPASS"])
                seen.append(helper)
                self.assertNotIn("dummy-test", helper.read_text())
                self.assertEqual("dummy-test", env["MIRROR_PASSWORD"])
                self.assertEqual(b"dummy-test\n", run([helper, "Password for 'https://seanqinrhonin@gitee.com': "],
                                                        env=env, capture_output=True, check=True).stdout)
                self.assertNotEqual(0, run([helper, "Password for 'https://example.invalid': "],
                                            env=env, capture_output=True).returncode)
                return subprocess.CompletedProcess(cmd, 1, b"dummy-test", b"dummy-test")
            self.assertNotIn("MIRROR_PASSWORD", env)
            self.assertNotIn("GIT_ASKPASS", env)
            return run(cmd, env=env, **kwargs)

        with patch.dict(os.environ, GITEE_TOKEN="dummy-test", GIT_TRACE="1"), \
                patch.object(mirror.subprocess, "run", side_effect=intercept), \
                self.assertRaises(RuntimeError) as error:
            mirror.sync_refs("dummy-test")
        self.assertNotIn("dummy-test", str(error.exception))
        self.assertEqual(len(seen), 1)
        self.assertFalse(seen[0].exists())


if __name__ == "__main__":
    unittest.main()
