"""One way mirror of the public PoB2-ZH repository. Writes require --apply."""
import argparse
import hashlib
import http.client
import json
import os
import re
import secrets
import sys
import time
from urllib.parse import urljoin, urlsplit

from gitee_git import sync_refs

SOURCE = "sorrysy7/PathOfBuilding-PoE2-ZH"
TARGET = "seanqinrhonin/PathOfBuilding-PoE2-ZH"
GH = "https://github.com/" + SOURCE
GT = "https://gitee.com/" + TARGET
GH_API = "https://api.github.com/repos/" + SOURCE
GT_API = "https://gitee.com/api/v5/repos/" + TARGET
INSTALLERS = ("PoB2-ZH-Windows-x64.zip", "PoB2-ZH-macOS-arm64.zip")
SUMS = "SHA256SUMS.txt"
FILES = (*INSTALLERS, SUMS)
MAX = 100_000_000
STABLE = re.compile(r"v(\d+)\.(\d+)\.(\d+)", re.ASCII)
MIN_VERSION = (1, 7, 1)  # Do not republish older archives.


class MirrorError(RuntimeError):
    pass


def require(condition, reason):
    if not condition:
        raise MirrorError(reason)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def upload_blocks(body):
    # One multipart POST, with Content-Length. A single sendall() makes the
    # socket timeout a deadline for the entire ZIP, even if data keeps moving.
    # Bound each write so a healthy slow connection can finish.
    view = memoryview(body)
    block = 128 * 1024
    for start in range(0, len(view), block):
        yield view[start:start + block]


def request(url, *, method="GET", token="", body=None, mime=None, limit=8 << 20, public=False):
    """Never send API credentials on asset requests or follow authenticated redirects."""
    if public:
        require(not token and method == "GET", "公开下载不允许携带授权")
    elif token:
        require(url.startswith((GH_API + "/", GT_API + "/")), "无效的 API 目标")
    headers = {"User-Agent": "PoB2-ZH-Mirror/1", "Accept-Encoding": "identity"}
    if token:
        headers["Authorization"] = "Bearer " + token
    if mime:
        headers["Content-Type"] = mime
    for _ in range(7):
        dest = urlsplit(url)
        host = dest.hostname or ""
        require(dest.scheme == "https" and dest.netloc == host and
                (host in {"api.github.com", "github.com", "gitee.com"} or
                 host.endswith((".gitee.com", ".giteeusercontent.com", ".githubusercontent.com"))),
                "下载来源不受支持")
        attachment = method == "POST" and dest.path.endswith("/attach_files") and isinstance(body, bytes)
        conn = http.client.HTTPSConnection(host, timeout=240 if attachment else 100)
        try:
            path = dest.path + ("?" + dest.query if dest.query else "")
            payload = body
            if attachment:
                headers["Content-Length"] = str(len(body))
                payload = upload_blocks(body)
            conn.request(method, path, payload, headers)
            r = conn.getresponse()
            if public and r.status in (301, 302, 303, 307, 308):
                location = r.getheader("Location")
                require(location, "下载重定向缺少目标")
                url = urljoin(url, location)
                continue
            if not 200 <= r.status < 300:
                # No response bodies, headers, or temporary signed URLs in logs.
                return r.status, b""
            data = r.read(limit + 1)
            require(len(data) <= limit, "远端文件或响应超出上限")
            return r.status, data
        finally:
            conn.close()
    raise MirrorError("下载重定向次数过多")


def read(url, *, wait_for_upload=False, **kwargs):
    status = 0
    for attempt in range(4):
        if attempt:
            time.sleep(3 * attempt)
        try:
            status, data = request(url, **kwargs)
        except (OSError, http.client.HTTPException):
            status = 0
        if status == 200:
            return data
        if status == 404 and not wait_for_upload:
            return None
        if status not in (0, 404, 408, 429) and status < 500:
            break
    raise MirrorError(f"{urlsplit(url).hostname} 读取失败，HTTP {status or '连接异常'}")


def api_list(url, token):
    for page in range(1, 21):
        data = read(f"{url}?per_page=100&page={page}", token=token)
        require(data is not None, "找不到发行列表")
        items = json.loads(data)
        require(isinstance(items, list), "发行列表格式错误")
        yield from items
        if len(items) < 100:
            return
    raise MirrorError("发行列表分页超出上限")


def post(url, token, payload, mime):
    # Do not blindly retry a POST after a timeout. Next reconciliation first
    # checks the release ID and existing filenames to avoid duplicate uploads.
    require(token and url.startswith(GT_API + "/releases"), "缺少 Gitee 授权或目标不符")
    status, data = request(url, method="POST", token=token, body=payload, mime=mime)
    require(status in (200, 201, 204), f"Gitee 写入失败，HTTP {status}。下次运行将重新核对")
    return data


def validate_assets(release):
    result = {}
    for item in release["assets"]:
        name = item["name"]
        if name not in FILES:
            continue
        require(name not in result and item.get("state") == "uploaded", "发行附件重复或仍在上传")
        require(0 < item["size"] <= (1024 if name == SUMS else MAX), "附件超出大小限制")
        require(re.fullmatch(r"sha256:[0-9a-f]{64}", item.get("digest") or ""), "GitHub 附件缺少 SHA-256")
        result[name] = item
    require(set(result) == set(FILES), "发行附件尚未齐备，需要两份安装器和校验清单")
    return result


def matches(data, asset):
    return (data is not None and len(data) == asset["size"] and
            "sha256:" + digest(data) == asset["digest"])


def download(host, tag, asset, *, after_upload=False):
    name = asset["name"]
    data = read(f"{host}/releases/download/{tag}/{name}", public=True,
                limit=asset["size"], wait_for_upload=after_upload)
    if data is None and host == GT and not after_upload:
        return None
    require(matches(data, asset), f"{tag} {name} 与 GitHub 的摘要或长度不一致，停止且不覆盖")
    return data


def originals(tag, assets):
    manifest = download(GH, tag, assets[SUMS])
    expected = {a["digest"][7:] + "  " + n for n, a in assets.items() if n in INSTALLERS}
    lines = manifest.decode("ascii").splitlines()
    require(len(lines) == 2 and set(lines) == expected, f"{tag} 校验清单与 GitHub 附件不一致")
    return {SUMS: manifest, **{n: download(GH, tag, assets[n]) for n in INSTALLERS}}


def metadata(release):
    tag = release["tag_name"]
    text = release.get("body") or ""
    # Preserve links to upstream projects and to the GitHub release itself.
    for prefix in ("/releases/download/" + tag + "/", "/blob/" + tag + "/"):
        text = text.replace(GH + prefix, GT + prefix)
    return dict(tag_name=tag, name=release.get("name") or tag, body=text,
                target_commitish="main", prerelease=False)


def release_id(record, tag):
    require(isinstance(record, dict) and record.get("tag_name") == tag and
            not record.get("prerelease") and type(record.get("id")) is int and record["id"] > 0,
            f"{tag} 缺少匹配的正式发行 ID")
    return record["id"]


def upload(rid, name, data, token):
    boundary = "----pob2" + secrets.token_hex(18)
    mime = "text/plain" if name == SUMS else "application/zip"
    part = (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
            f"Content-Type: {mime}\r\n\r\n").encode()
    post(f"{GT_API}/releases/{rid}/attach_files", token,
         part + data + f"\r\n--{boundary}--\r\n".encode(), "multipart/form-data; boundary=" + boundary)


def attachments(rid, record, token):
    # Some Gitee installations return the attachment array inside the
    # release instead of implementing the optional list endpoint.
    raw = read(f"{GT_API}/releases/{rid}/attach_files", token=token)
    rows = json.loads(raw) if raw is not None else record.get("assets", [])
    if isinstance(rows, dict):
        rows = rows.get("attach_files") or rows.get("data") or rows.get("assets") or []
    require(isinstance(rows, list), "附件列表格式不符")
    return {f.get("name") or f.get("filename") or
            urlsplit(f.get("browser_download_url", "")).path.split("/")[-1] for f in rows}


def sync_release(release, existing, token, *, dry_run, verify):
    tag = release["tag_name"]
    assets = validate_assets(release)
    rid = release_id(existing, tag) if existing else None
    present = set()
    if rid:
        # The checksums file is published last. Check the public URL and the
        # attachment inventory before assuming that a previous run finished.
        present = attachments(rid, existing, token)
        if not verify and set(FILES) <= present:
            download(GT, tag, assets[SUMS], after_upload=True)
            print(tag, "三个附件齐全，公开校验清单一致")
            return
    # Validate every required file before creating a public release.
    data = originals(tag, assets)
    missing = []
    for name in FILES:
        if not rid or download(GT, tag, assets[name]) is None:
            require(name not in present, f"{tag} 已有同名附件但暂不可下载，保留等待重试")
            missing.append(name)
    if not missing:
        print(tag, "已匿名比对三个附件，全部一致")
        return
    print(tag, "待补齐", ", ".join(missing))
    if dry_run:
        return
    if not rid:
        raw = post(GT_API + "/releases", token,
                   json.dumps(metadata(release), ensure_ascii=False).encode(), "application/json")
        rid = release_id(json.loads(raw), tag)
    for name in missing:
        print(tag, "开始上传", name, len(data[name]), "字节")
        upload(rid, name, data[name], token)
        download(GT, tag, assets[name], after_upload=True)
        print(tag, "已上传并核对", name, digest(data[name]))


def sync_releases(refs, token, gh_token, *, dry_run, verify_latest):
    published = []
    for r in api_list(GH_API + "/releases", gh_token):
        match = STABLE.fullmatch(r["tag_name"])
        if not match or r["draft"] or r["prerelease"]:
            continue
        version = tuple(map(int, match.groups()))
        if version >= MIN_VERSION:
            published.append((version, r))
    require(published, "找不到 GitHub 正式发行版")
    # A tags/{tag} response may describe a bare Git tag. Only a real release
    # from this list with a positive ID is eligible for attachment operations.
    indexed = {}
    for row in api_list(GT_API + "/releases", token):
        key = row.get("tag_name")
        if type(row.get("id")) is int and row["id"] > 0:
            require(key not in indexed, "Gitee 同一标签有多个发行版")
            indexed[key] = row
    for i, (_, r) in enumerate(sorted(published, key=lambda item: item[0], reverse=True)):
        tag = r["tag_name"]
        require("refs/tags/" + tag in refs, "GitHub 正式版缺少关联的 Git 标签")
        sync_release(r, indexed.get(tag), token, dry_run=dry_run, verify=verify_latest and i == 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true", help="允许向指定 Gitee 仓库写入")
    parser.add_argument("--verify-latest", action="store_true", help="匿名下载最新正式版附件并比对")
    parser.add_argument("--refs-only", action="store_true", help="只同步正式分支及标签")
    args = parser.parse_args()
    token = os.environ.pop("GITEE_TOKEN", "")
    gh_token = os.environ.pop("GH_TOKEN", "")
    try:
        require(not args.apply or token, "尚未配置 GITEE_TOKEN")
        refs = sync_refs(token, dry_run=not args.apply)
        if not args.refs_only:
            sync_releases(refs, token, gh_token, dry_run=not args.apply, verify_latest=args.verify_latest)
    except RuntimeError as e:
        sys.exit(str(e))
    except (ValueError, KeyError, TypeError, OSError, http.client.HTTPException) as e:
        sys.exit(f"镜像任务异常 {type(e).__name__}。请检查网络、授权或发行信息后重试。")
    print("同步核验完成" if args.apply else "只读核对完成，未写入")


if __name__ == "__main__":
    main()
