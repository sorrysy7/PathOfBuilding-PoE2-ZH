"""Build a signed plugin feed. No remote access or publication without --publish."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPO = "sorrysy7/PathOfBuilding-PoE2-ZH"
BRANCH = "plugin-updates"
LIMIT = 4 * 1024 * 1024
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+")


class ReleaseError(Exception):
    pass


def require(condition, message):
    if not condition:
        raise ReleaseError(message)


def target():
    config = json.loads((ROOT / "compatibility.json").read_bytes())
    engine = config["stable"]
    release = config["versions"][engine]
    host = release["plugin"]
    require(release["status"] == "stable" and VERSION.fullmatch(engine) and VERSION.fullmatch(host),
            "兼容清单没有有效的稳定版本")
    return engine, host


def run(*args, data=None):
    # Keep credentials, API response bodies and signer errors out of build logs.
    return subprocess.run(args, cwd=ROOT, input=data if data is not None else b"",
                          capture_output=True, timeout=180, check=False)


def cli(*args):
    result = run(*args)
    require(result.returncode == 0, f"{args[0]} {args[1]} 未成功，请检查工具、签名配置和输入")
    return result.stdout


def api(path, method="GET", payload=None, *, raw=False, missing=False):
    # Raw media works above the GitHub Contents API inline 1 MiB limit.
    accept = "application/vnd.github.raw+json" if raw else "application/vnd.github+json"
    args = ["gh", "api", "--hostname", "github.com", "--include", "--method", method,
            "-H", "Accept: " + accept, f"repos/{REPO}/{path}"]
    data = None
    if payload is not None:
        args += ["--input", "-"]
        data = json.dumps(payload).encode("utf-8")
    result = run(*args, data=data)
    parts = re.split(rb"\r?\n\r?\n", result.stdout, maxsplit=1)
    status = re.match(rb"HTTP/[0-9.]+ ([0-9]{3})\b", parts[0])
    code = int(status[1]) if status else 0
    if code == 404 and missing and method == "GET":
        return None
    if method == "POST" and path == "dispatches":
        # A successful repository_dispatch returns HTTP 204 without JSON.
        require(result.returncode == 0 and code == 204, "GitHub 未确认同步通知")
        return None
    require(result.returncode == 0 and 200 <= code < 300 and len(parts) == 2,
            f"GitHub 请求未成功（{method}，HTTP {code or '未知'}），请检查权限和远端状态")
    return parts[1] if raw else json.loads(parts[1])


def branch(name, *, missing=False):
    ref = api(f"git/ref/heads/{name}", missing=missing)
    if ref is None and missing:
        return None
    sha = ref["object"]["sha"]
    require(ref["ref"] == "refs/heads/" + name and ref["object"]["type"] == "commit"
            and re.fullmatch(r"[0-9a-f]{40}", sha), "远端分支引用不正确")
    return sha


def approved_head():
    require(not cli("git", "status", "--porcelain=v1", "--untracked-files=all", "--ignore-submodules=none"),
            "发布前请提交工作区内的所有改动")
    head = cli("git", "rev-parse", "--verify", "HEAD").decode("ascii").strip()
    origin = cli("git", "rev-parse", "--verify", "refs/remotes/origin/main").decode("ascii").strip()
    require(head == origin == branch("main"), "HEAD、本地 origin/main 和线上 main 必须一致")
    page = api(f"actions/workflows/candidates.yml/runs?branch=main&head_sha={head}&per_page=1")
    runs = page["workflow_runs"]
    require(runs, "当前提交还没有 candidates.yml 校验记录")
    latest = runs[0]
    require(latest["head_sha"] == head and latest["head_branch"] == "main"
            and latest["head_repository"]["full_name"] == REPO
            and latest["event"] in {"push", "workflow_dispatch"}
            and latest["status"] == "completed" and latest["conclusion"] == "success",
            "当前提交最新一次 candidates.yml 校验尚未成功")
    return head


def verify(path, engine, host):
    require(0 < path.stat().st_size <= LIMIT, "更新包为空或超过 4 MiB")
    body = path.read_bytes()
    meta = json.loads(cli("go", "run", "./cmd/pluginpack", "verify", "-in", str(path)))
    revision = meta["revision"]
    require((meta["engine"], meta["host"]) == (engine, host)
            and type(revision) is int and 1 <= revision <= 2147483647
            and meta["bytes"] == len(body) and meta["sha256"] == hashlib.sha256(body).hexdigest(),
            "签名包版本、大小或摘要不符")
    return revision, body


def publish(head, engine, host, revision, body, temp):
    path = f"contents/{engine}-{host}.json"
    tip = branch(BRANCH, missing=True)
    # A new branch inherits main. Verify any file there before creating a ref.
    previous = api(f"{path}?ref={tip or head}", raw=True, missing=True)
    update = {"branch": BRANCH, "message": f"Update {engine}-{host} plugins to r{revision}"}
    if previous is not None:
        old = temp / "previous.json"
        old.write_bytes(previous)
        prior, _ = verify(old, engine, host)
        require(revision > prior or previous == body,
                f"已发布 r{prior}，内容不同必须使用更高修订号")
        # The immutable commit's raw bytes identify the exact Git blob to replace.
        update["sha"] = hashlib.sha1(f"blob {len(previous)}\0".encode() + previous).hexdigest()
    require(approved_head() == head, "打包期间主分支发生了变化")
    if tip is None:
        ref = api("git/refs", "POST", {"ref": "refs/heads/" + BRANCH, "sha": head})
        require(ref["ref"] == "refs/heads/" + BRANCH and ref["object"]["sha"] == head,
                "新建的更新分支不符合预期")
    if body != previous:
        # Omit sha only for creation. A concurrent change must fail, never retry blindly.
        update["content"] = base64.b64encode(body).decode("ascii")
        api(path, "PUT", update)
    current = branch(BRANCH)
    require(api(f"{path}?ref={current}", raw=True) == body, "发布后远端内容与已验签包不一致")
    # Also notify on an identical retry, so a missed event can be recovered
    # without writing another plugin revision or sharing the signing key.
    try:
        api("dispatches", "POST", {"event_type": "gitee-mirror"})
    except (ReleaseError, OSError, subprocess.SubprocessError):
        print("[警告] 插件已在 GitHub 发布并核验，但未能确认 Gitee 同步通知。可用同一修订号重试通知。",
              file=sys.stderr)


def build(revision, *, upload=False):
    require(type(revision) is int and 1 <= revision <= 2147483647, "修订号须为 1 至 2147483647 的整数")
    head = approved_head() if upload else None
    engine, host = target()
    dist = ROOT / "dist"
    require(not dist.is_symlink(), "dist 不能是符号链接")
    dist.mkdir(exist_ok=True)
    output = dist / f"{engine}-{host}.json"
    with tempfile.TemporaryDirectory(dir=dist) as scratch:
        temp = Path(scratch)
        candidate = temp / output.name
        cli("go", "run", "./cmd/pluginpack", "pack", "-revision", str(revision), "-out", str(candidate))
        actual, body = verify(candidate, engine, host)
        require(actual == revision, "签名包修订号不符")
        if upload:
            publish(head, engine, host, revision, body, temp)
        candidate.replace(output)
    return output


def main():
    parser = argparse.ArgumentParser(allow_abbrev=False, description="生成并验签本地插件更新包")
    parser.add_argument("--revision", type=int, required=True, help="正整数修订号")
    parser.add_argument("--publish", action="store_true", help="经提交和候选构建校验后发布到插件分支")
    args = parser.parse_args()
    try:
        output = build(args.revision, upload=args.publish)
    except ReleaseError as exc:
        parser.error(str(exc))
    except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError, IndexError):
        parser.error("命令、文件或返回格式异常，未能确认完成，请先检查线上版本")
    print(f"已生成并验签 dist/{output.name} r{args.revision}")
    if args.publish:
        print(f"已核对 https://raw.githubusercontent.com/{REPO}/refs/heads/{BRANCH}/{output.name}")


if __name__ == "__main__":
    main()
