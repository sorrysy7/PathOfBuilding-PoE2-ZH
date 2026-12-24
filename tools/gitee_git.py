"""Fast-forward public Gitee refs from a disposable, anonymous GitHub fetch."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

SOURCE = "https://github.com/sorrysy7/PathOfBuilding-PoE2-ZH.git"
TARGET = "https://gitee.com/seanqinrhonin/PathOfBuilding-PoE2-ZH.git"
HEADS = ("refs/heads/main", "refs/heads/plugin-updates", "refs/heads/zh-updates")
OPTIONAL_HEADS = ("refs/heads/engine-updates",)
TAG = re.compile(r"refs/tags/v[0-9]+\.[0-9]+\.[0-9]+(?:-zh\.[0-9]+)?")
_PROTOCOL = "https"
_ASKPASS = """#!/bin/sh
case "$1" in
  "Password for 'https://seanqinrhonin@gitee.com'"*) printf '%s\\n' "$MIRROR_PASSWORD" ;;
  *) exit 1 ;;
esac
"""


def _git(root, *args, token=None, failure=None):
    # Whitelist the environment. In particular, inherit no secrets, Git URL
    # rewrites, tracing or settings from the runner's checked-out repository.
    env = dict(PATH=os.defpath, HOME=str(root), LC_ALL="C", GIT_TERMINAL_PROMPT="0",
               GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
               GIT_ALLOW_PROTOCOL=_PROTOCOL)
    if token is not None:
        if args[0] != "push" or not token or any(c in token for c in "\r\n\0"):
            raise RuntimeError("无法使用 Gitee 写入凭据")
        helper = root / "askpass"
        helper.write_text(_ASKPASS, encoding="ascii")
        helper.chmod(0o700)
        env.update(GIT_ASKPASS=str(helper), MIRROR_PASSWORD=token)
    cmd = ["git", "-c", "credential.helper=", "-c", "credential.username=seanqinrhonin",
           "-c", "http.followRedirects=false", "-c", "core.hooksPath=/dev/null",
           "-c", "push.followTags=false", *args]
    try:
        result = subprocess.run(cmd, cwd=root, env=env, stdin=subprocess.DEVNULL,
                                capture_output=True, timeout=180)
    except (OSError, subprocess.TimeoutExpired):
        raise RuntimeError(f"git {args[0]} 未能运行或超时") from None
    if result.returncode:
        # Remote output can include credentials and runner workflow commands.
        raise RuntimeError(failure or f"git {args[0]} 失败，请检查连接、权限和远端状态")
    return result.stdout.decode("utf-8", errors="replace").strip()


def _refs(root, url):
    rows = _git(root, "ls-remote", "--refs", url, *HEADS, *OPTIONAL_HEADS, "refs/tags/v*")
    refs = {}
    for row in rows.splitlines():
        oid, _, ref = row.partition("\t")
        if ref in HEADS or ref in OPTIONAL_HEADS or TAG.fullmatch(ref):
            if ref in refs or not re.fullmatch(r"[0-9a-f]{40}", oid):
                raise RuntimeError("远端 Git 引用无效")
            refs[ref] = oid
    return refs


def sync_refs(token: str, *, dry_run: bool = False) -> dict[str, str]:
    """Return the upstream snapshot, retaining raw object IDs for annotated tags."""
    with tempfile.TemporaryDirectory(prefix="pob-gitee-") as tmp:
        root = Path(tmp)
        _git(root, "init", "--bare", "--quiet")
        source, target = _refs(root, SOURCE), _refs(root, TARGET)
        if not all(ref in source for ref in HEADS):
            raise RuntimeError("GitHub 缺少正式分支，已停止同步")
        changes = sorted(ref for ref, oid in source.items() if target.get(ref) != oid)
        if not changes:
            print("GitHub 与 Gitee 的正式分支和版本标签已一致")
            return source
        if any(TAG.fullmatch(ref) and ref in target for ref in changes):
            raise RuntimeError("Gitee 存在同名不同内容的标签，已停止同步")
        _git(root, "fetch", "--quiet", "--no-tags", "--no-recurse-submodules", SOURCE,
             *(f"{ref}:{ref}" for ref in changes))
        for ref in changes:
            if _git(root, "rev-parse", "--verify", ref) != source[ref]:
                raise RuntimeError("读取期间 GitHub 已更新，请重试")
            if ref in target:
                _git(root, "merge-base", "--is-ancestor", target[ref], source[ref],
                     failure=f"{ref} 无法快进，保留 Gitee 端的提交")
        if dry_run:
            print("预览，本次不写入 Gitee", *changes)
            return source
        # Pin each source object. Ordinary push protects against a competing
        # non-fast-forward update between the checks and the server transaction.
        _git(root, "push", "--quiet", TARGET,
             *(f"{source[ref]}:{ref}" for ref in changes), token=token)
        actual = _refs(root, TARGET)
        if any(actual.get(ref) != oid for ref, oid in source.items()):
            raise RuntimeError("Gitee 推送后的公开引用与本次快照不一致")
        print("已同步并核对", *changes)
        return source
