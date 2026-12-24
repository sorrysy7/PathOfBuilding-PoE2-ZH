import hashlib
import json
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

import gitee_mirror as m

TAG = "v1.8.0"
REFS = {"refs/tags/" + TAG: "a" * 40}
TOKEN = "simulated-secret-for-test"


def fake_files():
    data = {n: b"unique installer " + n.encode() for n in m.INSTALLERS}
    data[m.SUMS] = "".join(hashlib.sha256(v).hexdigest() + "  " + n + "\n"
                           for n, v in data.items()).encode()
    return data


def meta(data):
    return [{"name": n, "size": len(v), "state": "uploaded",
             "digest": "sha256:" + m.digest(v)} for n, v in data.items()]


class MirrorTests(unittest.TestCase):
    def setUp(self):
        self.src = fake_files()
        self.target = {}
        self.published = dict(tag_name=TAG, name="1.8", body=m.GH + "/releases/download/" + TAG +
                              "/" + m.SUMS + " " + m.GH + "/releases/tag/" + TAG,
                              draft=False, prerelease=False, assets=meta(self.src))
        self.releases = [self.published]
        self.existing = []
        self.writes = []
        self.list_allowed = True
        self.fail_after_upload = False
        self.public_downloads = []
        patched = patch.object(m, "request", side_effect=self.http)
        patched.start()
        self.addCleanup(patched.stop)

    def http(self, url, *, token="", method="GET", body=None, mime=None, public=False, **kwargs):
        if public:
            self.assertEqual(token, "")
            self.assertEqual(method, "GET")
            self.assertTrue(url.startswith((m.GH + "/", m.GT + "/")))
            name = url.rsplit("/", 1)[-1]
            self.public_downloads.append(name)
            files = self.src if url.startswith(m.GH + "/") else self.target
            return (200, files[name]) if name in files else (404, b"")
        if url.startswith(m.GH_API + "/"):
            self.assertEqual(token, "github")
            self.assertEqual(method, "GET")
            return 200, json.dumps(self.releases).encode()
        self.assertEqual(token, TOKEN)
        self.assertTrue(url.startswith(m.GT_API + "/releases"))
        if method == "GET":
            if "/attach_files" in url:
                if not self.list_allowed:
                    return 404, b""
                return 200, json.dumps([{"name": n} for n in self.target]).encode()
            return 200, json.dumps(self.existing).encode()
        self.assertEqual(method, "POST")
        self.assertNotIn(TOKEN, url)
        self.assertNotIn(TOKEN.encode(), body)
        if url == m.GT_API + "/releases":
            self.writes.append("release")
            new = json.loads(body)
            self.assertFalse(new["prerelease"])
            self.assertIn(m.GT + "/releases/download", new["body"])
            self.assertIn(m.GH + "/releases/tag", new["body"])
            self.existing = [dict(new, id=42)]
            return 201, json.dumps(self.existing[0]).encode()
        self.assertEqual(url, m.GT_API + "/releases/42/attach_files")
        name = body.split(b'filename="')[1].split(b'"')[0].decode()
        self.assertIn(name, m.FILES)
        self.assertIn(self.src[name], body)
        self.assertNotIn(name, self.target)
        self.target[name] = self.src[name]
        self.writes.append(name)
        if self.fail_after_upload:
            self.fail_after_upload = False
            raise TimeoutError
        return 201, b""

    def sync(self, preview=False, full=False):
        m.sync_releases(REFS, TOKEN, "github", dry_run=preview, verify_latest=full)

    def test_publish_only_intended_assets_and_resume(self):
        self.published["assets"] += meta({"full-original.zip": b"do not mirror"})
        self.existing = [dict(tag_name=TAG, id=0)]  # bare tag is not a Release
        self.sync(preview=True)
        self.assertFalse(self.writes)
        self.sync()
        self.assertEqual(self.writes, ["release", *m.FILES])
        self.writes.clear()
        self.public_downloads.clear()
        self.sync()
        self.assertFalse(self.writes)
        self.assertEqual(self.public_downloads, [m.SUMS])
        self.sync(full=True)
        self.assertFalse(self.writes)
        self.assertEqual(self.target, self.src)

    def test_timeout_preserves_progress(self):
        self.fail_after_upload = True
        with self.assertRaises(TimeoutError):
            self.sync()
        self.list_allowed = False
        self.sync()
        self.assertEqual(self.writes, ["release", *m.FILES])

    def test_missing_asset_and_conflict(self):
        self.existing = [dict(tag_name=TAG, id=42)]
        self.target = {m.SUMS: self.src[m.SUMS], m.INSTALLERS[1]: b"do not replace"}
        with self.assertRaises(m.MirrorError):
            self.sync()
        self.assertFalse(self.writes)
        self.target[m.INSTALLERS[1]] = self.src[m.INSTALLERS[1]]
        self.sync()
        self.assertEqual(self.writes, [m.INSTALLERS[0]])

    def test_release_not_ready(self):
        self.published["assets"].pop()
        with self.assertRaises(m.MirrorError):
            self.sync()
        self.assertFalse(self.writes)

    def test_checksum_policy(self):
        self.src[m.SUMS] = b"wrong"
        self.published["assets"] = meta(self.src)
        with self.assertRaises(m.MirrorError):
            self.sync()
        self.assertFalse(self.writes)

    def test_modified_zip_never_published(self):
        self.src[m.INSTALLERS[0]] += b"altered"
        with self.assertRaises(m.MirrorError):
            self.sync()
        self.assertFalse(self.writes)

    def test_no_drafts_previews_or_retroactive_releases(self):
        for changes in [dict(draft=True), dict(prerelease=True), dict(tag_name="v2.0.0-rc1"),
                        dict(tag_name="v1.7.0"), dict(tag_name="v1.8.0/../../escape")]:
            self.releases.append(dict(self.published, **changes))
        self.sync()
        self.assertEqual(self.writes, ["release", *m.FILES])


class TransportTests(unittest.TestCase):
    @patch("gitee_mirror.http.client.HTTPSConnection")
    def test_large_attachment_uses_bounded_writes_in_one_post(self, conn):
        response = conn.return_value.getresponse.return_value
        response.status = 201
        response.read.return_value = b""
        body = bytes(range(256)) * 1857
        m.post(m.GT_API + "/releases/123/attach_files", TOKEN, body, "multipart/form-data")
        conn.assert_called_once_with("gitee.com", timeout=240)
        request = conn.return_value.request
        self.assertEqual(request.call_count, 1)
        method, path, stream, headers = request.call_args.args
        self.assertEqual(method, "POST")
        self.assertTrue(path.endswith("/123/attach_files"))
        self.assertEqual(headers["Content-Length"], str(len(body)))
        self.assertNotIn("Transfer-Encoding", headers)
        blocks = list(stream)
        self.assertGreater(len(blocks), 1)
        self.assertTrue(all(0 < len(block) <= 128 * 1024 for block in blocks))
        self.assertEqual(b"".join(blocks), body)

    @patch("gitee_mirror.http.client.HTTPSConnection")
    def test_no_api_redirect_and_no_secret_on_cdn(self, conn):
        reply = conn.return_value.getresponse.return_value
        reply.status = 302
        reply.getheader.return_value = "https://evil.invalid/a"
        self.assertEqual(m.request(m.GT_API + "/releases", token=TOKEN)[0], 302)
        self.assertEqual(conn.call_count, 1)
        with self.assertRaises(m.MirrorError):
            m.request(m.GT + "/download", public=True)
        self.assertEqual(conn.call_count, 2)
        self.assertNotIn("Authorization", conn.return_value.request.call_args.args[3])
        for bad in ["http://gitee.com/x", "https://gitee.com.evil.invalid/a",
                    "https://gitee.com@evil.invalid/a", "https://gitee.com:8080/"]:
            with self.assertRaises(m.MirrorError):
                m.request(bad, public=True)
        self.assertEqual(conn.call_count, 2)

    def test_write_requires_secret(self):
        e = subprocess.run([sys.executable, "-B", str(Path(m.__file__)), "--apply"], capture_output=True, env={})
        self.assertNotEqual(e.returncode, 0)
        self.assertIn(b"GITEE_TOKEN", e.stderr)


if __name__ == "__main__":
    unittest.main()
