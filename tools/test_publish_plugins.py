"""Offline fixtures. All Git, Go, signer and GitHub calls are simulated."""
import base64
from contextlib import redirect_stderr
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import publish_plugins as feed


HEAD = "1" * 40
TIP = "2" * 40
NAME = "0.26.0-1.7.0.json"


def package(revision):
    return json.dumps({"revision": revision}).encode() + b" " * (1024 * 1024) + b"\n"


class PublisherTests(unittest.TestCase):
    def setUp(self):
        td = tempfile.TemporaryDirectory()
        self.addCleanup(td.cleanup)
        self.root = Path(td.name)
        self.output = self.root / "dist" / NAME
        (self.root / "compatibility.json").write_text(json.dumps({
            "stable": "0.26.0", "versions": {"0.26.0": {"plugin": "1.7.0", "status": "stable"}}
        }))
        self.old = self.tip = None
        self.dirty = False
        self.origin = self.online = HEAD
        self.run_info = {"head_sha": HEAD, "head_branch": "main", "head_repository": {"full_name": feed.REPO},
                         "event": "push", "status": "completed", "conclusion": "success"}
        self.writes = []
        self.calls = []
        self.dispatch_error = None
        self.conflict = self.corrupt_readback = self.bad_verify = False
        for name, replacement in (("ROOT", self.root), ("run", self.command)):
            mock = patch.object(feed, name, replacement)
            mock.start()
            self.addCleanup(mock.stop)

    def command(self, *args, data=None):
        self.calls.append(args[0])
        def answer(body, error=False):
            return subprocess.CompletedProcess(args, int(error), body, b"private diagnostic")
        if args[0] == "git":
            if args[1] == "status":
                return answer(b" M file" if self.dirty else b"")
            return answer((self.origin if args[-1] == "refs/remotes/origin/main" else HEAD).encode())
        if args[0] == "go":
            self.assertEqual(args[:3], ("go", "run", "./cmd/pluginpack"))
            path = Path(args[-1])
            if args[3] == "pack":
                path.write_bytes(package(int(args[5])))
                return answer(b"")
            self.assertEqual(args[3], "verify")
            body = path.read_bytes()
            if self.bad_verify or body == b"invalid":
                return answer(b"private diagnostic", True)
            return answer(json.dumps({"engine": "0.26.0", "host": "1.7.0",
                                      "revision": json.loads(body)["revision"], "bytes": len(body),
                                      "sha256": hashlib.sha256(body).hexdigest()}).encode())
        self.assertEqual(args[:4], ("gh", "api", "--hostname", "github.com"))
        method = args[args.index("--method") + 1]
        prefix = f"repos/{feed.REPO}/"
        path = next(a for a in args if a.startswith(prefix))[len(prefix):]
        def http(obj, code=200):
            payload = obj if isinstance(obj, bytes) else json.dumps(obj).encode()
            return answer(f"HTTP/2.0 {code} Reply\r\nX-Test: 1\r\n\r\n".encode() + payload, code >= 400)
        if method == "GET":
            if path.startswith("git/ref/heads/"):
                sha = self.online if path.endswith("/main") else self.tip
                if not sha:
                    return http({}, 404)
                return http({"ref": "refs/heads/" + path.split("/")[-1], "object": {"type": "commit", "sha": sha}})
            if path.startswith("actions/workflows/candidates.yml/runs?"):
                self.assertIn("head_sha=" + HEAD, path)
                return http({"workflow_runs": [self.run_info] if self.run_info else []})
            self.assertIn("Accept: application/vnd.github.raw+json", args)
            self.assertEqual(path, f"contents/{NAME}?ref={self.tip or HEAD}")
            return http(self.old) if self.old is not None else http({}, 404)
        self.assertEqual(args[-2:], ("--input", "-"))
        payload = json.loads(data)
        if path == "dispatches":
            self.assertEqual(method, "POST")
            self.assertEqual(payload, {"event_type": "gitee-mirror"})
            self.writes.append("dispatch")
            if isinstance(self.dispatch_error, Exception):
                raise self.dispatch_error
            if self.dispatch_error:
                return http(b"private diagnostic", self.dispatch_error)
            return http(b"", 204)
        self.writes.append(method)
        if method == "POST":
            self.assertEqual(path, "git/refs")
            self.assertEqual(payload, {"ref": "refs/heads/plugin-updates", "sha": HEAD})
            self.assertIsNone(self.tip)
            self.tip = HEAD
            return http({"ref": payload["ref"], "object": {"sha": self.tip}}, 201)
        self.assertEqual((path, method), (f"contents/{NAME}", "PUT"))
        self.assertEqual(payload["branch"], "plugin-updates")
        if self.old is None:
            self.assertNotIn("sha", payload)
        else:
            git_blob = b"blob %d\0" % len(self.old) + self.old
            self.assertEqual(payload["sha"], hashlib.sha1(git_blob).hexdigest())
        if self.conflict:
            return http({}, 409)
        self.tip = "3" * 40
        self.old = b"corrupt" if self.corrupt_readback else base64.b64decode(payload["content"], validate=True)
        return http({}, 201)

    def test_local_is_default_and_bad_signature_preserves_previous(self):
        self.assertEqual(feed.build(1), self.output)
        self.assertEqual(self.calls, ["go", "go"])
        self.bad_verify = True
        with self.assertRaises(feed.ReleaseError) as error:
            feed.build(2)
        self.assertNotIn("private diagnostic", str(error.exception))
        self.assertEqual(self.output.read_bytes(), package(1))

    def test_first_publish_and_exact_retry(self):
        with redirect_stderr(io.StringIO()) as log:
            feed.build(1, upload=True)
            self.assertEqual(self.writes, ["POST", "PUT", "dispatch"])
            self.assertEqual(self.old, self.output.read_bytes())
            feed.build(1, upload=True)
            self.assertEqual(self.writes, ["POST", "PUT", "dispatch", "dispatch"])
        self.assertEqual(log.getvalue(), "")

    def test_dispatch_failure_warns_without_leaking_or_invalidating_publish(self):
        self.tip, self.old = TIP, package(1)
        failures = (403, 200, OSError("private diagnostic"),
                    subprocess.TimeoutExpired("private diagnostic", 180))
        for revision, failure in enumerate(failures, 2):
            with self.subTest(failure=type(failure).__name__), redirect_stderr(io.StringIO()) as log:
                self.dispatch_error = failure
                self.writes.clear()
                self.assertEqual(feed.build(revision, upload=True), self.output)
                self.assertEqual(self.writes, ["PUT", "dispatch"])
                self.assertEqual(self.old, self.output.read_bytes())
                self.assertIn("GitHub 发布并核验", log.getvalue())
                self.assertIn("Gitee", log.getvalue())
                self.assertNotIn("private diagnostic", log.getvalue())

    def test_large_file_upgrade_uses_previous_blob_sha(self):
        self.tip, self.old = TIP, package(2)
        feed.build(3, upload=True)
        self.assertEqual(self.writes, ["PUT", "dispatch"])
        self.assertEqual(self.old, package(3))

    def test_reject_invalid_previous_identical_revision_conflict_or_downgrade(self):
        self.tip = TIP
        for self.old in (b"invalid", package(2) + b" ", package(3)):
            with self.assertRaises(feed.ReleaseError):
                feed.build(2, upload=True)
        self.assertFalse(self.writes)

    def test_no_signing_or_writes_when_source_or_actions_disagree(self):
        for name, value in (("dirty", True), ("origin", TIP), ("online", TIP),
                            ("run_info", dict(self.run_info, head_sha=TIP)),
                            ("run_info", dict(self.run_info, conclusion="failure")),
                            ("run_info", dict(self.run_info, status="in_progress")),
                            ("run_info", None)):
            with patch.object(self, name, value), self.assertRaises(feed.ReleaseError):
                feed.build(1, upload=True)
        self.assertNotIn("go", self.calls)
        self.assertFalse(self.writes)

    def test_conflict_is_not_retried_and_mismatch_fails_after_put(self):
        self.tip, self.old = TIP, package(1)
        for name in ("conflict", "corrupt_readback"):
            self.writes.clear()
            with patch.object(self, name, True), self.assertRaises(feed.ReleaseError):
                feed.build(2, upload=True)
            self.assertEqual(self.writes, ["PUT"])

    def test_revision_bounds(self):
        for value in (-1, 0, True, 2147483648):
            with self.assertRaises(feed.ReleaseError):
                feed.build(value)
        self.assertFalse(self.calls)


if __name__ == "__main__":
    unittest.main()
