"""Read-only upstream monitor. Never install, import, or execute candidate content.

Use --base pinned.zip --candidate new.zip for a network-free review. Only the
optional --strings output contains English candidates and stays on the machine.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import stat
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit
from urllib.request import build_opener, HTTPRedirectHandler, Request
from xml.etree import ElementTree
from zipfile import ZipFile, BadZipFile

ROOT = Path(__file__).resolve().parents[1]
REPO = "PathOfBuildingCommunity/PathOfBuilding-PoE2"
LATEST = f"https://api.github.com/repos/{REPO}/releases/latest"
ASSET = "PathOfBuildingCommunity-PoE2-Portable.zip"
VERSION = re.compile(r"[0-9]{1,6}(?:\.[0-9]{1,6}){2}")
DIGEST = re.compile(r"[a-f0-9]{64}")
MIB = 1 << 20
MAX_ZIP = 1024 * MIB
ENTRY = {"Launch.lua", "LaunchServer.lua", "GameVersions.lua", "UpdateApply.lua",
         "UpdateCheck.lua", "Modules/Main.lua", "Modules/Build.lua", "Modules/Common.lua"}
# Only simple quoted literals are counted. Generated names and descriptions are
# useful, but internal identifiers, URLs, art paths, and escapes are noisy.
QUOTED = re.compile(rb'"([^"\\\r\n]{1,1024})"|\'([^\'\\\r\n]{1,1024})\'')
VISIBLE = re.compile(rb'\b(?:name|baseTypeName|description|displayName|label|tooltipText)\s*=')
SOURCE = re.compile(r"(?:Classes/|Modules/)?[A-Za-z0-9_]{1,100}\.lua")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def config(path):
    table = json.loads(path.read_text(encoding="utf-8"))
    version = table["stable"]
    selected = table["versions"][version]
    require(table["schema"] == 1 and VERSION.fullmatch(version) and selected["status"] == "stable",
            "未找到可用的基准版本")
    require(DIGEST.fullmatch(selected["sha256"]) and selected["files"] and
            all((SOURCE.fullmatch(k) or k == "Data/ModCache.lua") and DIGEST.fullmatch(v) for k, v in selected["files"].items()),
            "基准摘要或适配清单无效")
    return version, selected


def asset_url(version):
    return f"https://github.com/{REPO}/releases/download/v{version}/{ASSET}"


class ReleaseRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        parts = urlsplit(newurl)
        require(parts.scheme == "https" and parts.netloc in
                {"github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"},
                "下载重定向不属于预期的 GitHub 域名")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def request(url):
    return build_opener(ReleaseRedirect).open(
        Request(url, headers={"User-Agent": "PoB2-ZH-upstream-review"}), timeout=90)


def release(info):
    tag = info["tag_name"]
    require(info["draft"] is False and info["prerelease"] is False and
            tag.startswith("v") and VERSION.fullmatch(tag[1:]), "上游没有可识别的稳定版")
    assets = [asset for asset in info["assets"] if asset["name"] == ASSET]
    require(len(assets) == 1, "上游便携包缺失或重名，需人工确认")
    asset = assets[0]
    digest = asset.get("digest") or ""
    require(asset["browser_download_url"] == asset_url(tag[1:]) and
            asset["state"] == "uploaded" and 0 < asset["size"] <= MAX_ZIP and
            digest.startswith("sha256:") and DIGEST.fullmatch(digest[7:]),
            "上游便携包地址、状态、大小或 SHA-256 异常")
    return tag[1:], digest[7:], asset["size"]


def download(version, path, size=None):
    total = 0
    with request(asset_url(version)) as src, path.open("xb") as dest:
        while chunk := src.read(MIB):
            total += len(chunk)
            require(total <= (size or MAX_ZIP), "上游下载超出大小限制")
            dest.write(chunk)
    require(not size or total == size, "上游下载不完整")


def sha256(path):
    require(path.is_file() and path.stat().st_size <= MAX_ZIP, "便携包不存在或过大")
    digest = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(MIB):
            digest.update(chunk)
    return digest.hexdigest()


def collect(data, ui, words):
    for line in data.splitlines():
        if line.lstrip().startswith(b"--") or (not ui and not VISIBLE.search(line)):
            continue
        for match in QUOTED.finditer(line):
            text = (match[1] or match[2]).strip()
            if (re.fullmatch(rb"[\x20-\x7e]+", text) and b"/" not in text and
                    re.search(rb"[A-Za-z]{3,}", text) and (b" " in text or text[:1].isupper())):
                words.add(text.decode("ascii"))
                require(len(words) <= 200000, "英文候选数量异常")


def snapshot(path):
    """Bounded in-memory inspection with no extraction or script execution."""
    files, seen, words = {}, set(), set()
    version = None
    with ZipFile(path) as z:
        entries = z.infolist()
        require(len(entries) <= 30000 and sum(f.file_size for f in entries) <= 2 * MAX_ZIP,
                "压缩包中文件数量或解压大小异常")
        for f in entries:
            name = f.filename.rstrip("/")
            require(name.casefold() not in seen and len(name) < 512 and
                    not re.search(r"[\x00-\x1f\x7f:\\]", name) and
                    not set(name.split("/")).intersection({"", ".", ".."}) and
                    f.file_size <= 128 * MIB and not stat.S_ISLNK(f.external_attr >> 16),
                    "压缩包包含重复或异常条目")
            seen.add(name.casefold())
            if f.is_dir():
                continue
            data = z.read(f)
            files[name] = hashlib.sha256(data).hexdigest()
            if name == "manifest.xml":
                require(len(data) <= 4 * MIB and b"<!" not in data and b"\0" not in data,
                        "版本声明格式异常")
                root = ElementTree.fromstring(data.decode("utf-8"))
                require(root.tag == "PoBVersion" and len(root.findall("Version")) == 1,
                        "上游版本节点无效")
                version = root.find("Version").get("number", "")
            elif name.endswith(".lua") and (SOURCE.fullmatch(name) or
                                              name.startswith(("Data/", "TreeData/"))):
                require(len(data) <= 16 * MIB, "Lua 文件过大")
                collect(data, bool(SOURCE.fullmatch(name)), words)
    require(version and VERSION.fullmatch(version), "便携包缺少有效的版本号")
    return version, files, words


def compare(base, candidate, pin, expected=None):
    version, selected = pin
    require(sha256(base) == selected["sha256"], "基准 ZIP 与兼容清单摘要不符")
    digest = sha256(candidate)
    if expected:
        require(digest == expected[1], "GitHub 候选包与发布摘要不符")
    old, before, words = snapshot(base)
    require(old == version and all(before.get(k) == v for k, v in selected["files"].items()),
            "基准包版本或适配文件与清单不符")
    if digest == selected["sha256"]:
        require(not expected or old == expected[0], "发布标签和包内版本不符")
        return old, digest, "stable", {}, set()
    new, after, terms = snapshot(candidate)
    require(not expected or new == expected[0], "发布标签和包内版本不符")
    changes = {k for k in before.keys() | after.keys() if before.get(k) != after.get(k)}
    status = ("needs-review" if tuple(map(int, new.split("."))) >
              tuple(map(int, old.split("."))) else "blocked")
    added = terms - words
    groups = {
        "插件适配文件": sorted(changes.intersection(selected["files"])),
        "启动、更新与主界面": sorted(changes & ENTRY),
        "计算与词缀解析": sorted(p for p in changes if p == "Data/ModCache.lua" or SOURCE.fullmatch(p) and
                          p.startswith(("Modules/Calc", "Modules/Mod", "Modules/ItemTools",
                                        "Modules/Data", "Modules/StatDescriber", "Classes/Mod"))),
        "复查计算修复插件的技能数据": sorted(p for p in changes if
                         re.fullmatch(r"Data/Skills/[A-Za-z0-9_]+\.lua", p) or p in ("Data/Gems.lua", "Data/Global.lua")),
        "数据和天赋树": sum(p.startswith(("Data/", "TreeData/")) for p in changes),
        "原生运行库或程序": sum(p.lower().endswith((".exe", ".dll")) for p in changes),
        "所有改动文件（含增删）": len(changes),
        "新增英文候选（估计）": len(added),
    }
    return new, digest, status, groups, added


def online(pin):
    with request(LATEST) as src:
        raw = src.read(4 * MIB + 1)
    require(len(raw) <= 4 * MIB, "上游发布信息过大")
    version, digest, size = release(json.loads(raw))
    if version == pin[0]:
        # Same-tag replacement cannot be compared against the approved original
        # from that URL. Do not fetch or activate the replacement.
        status = "stable" if digest == pin[1]["sha256"] else "blocked"
        return version, digest, status, {}, set()
    with TemporaryDirectory() as name:
        base, candidate = Path(name)/"base.zip", Path(name)/"candidate.zip"
        download(pin[0], base)
        download(version, candidate, size)
        return compare(base, candidate, pin, (version, digest))


def report(pin, result):
    version, digest, status, groups, _ = result
    message = {"stable": "与已固定版本及摘要一致。", "blocked": "同号内容变更或版本倒退，已阻止升级。",
               "needs-review": "发现候选版本，需要复查兼容性。"}[status]
    lines = ["## PoB2 上游检查", "", f"基准 v{pin[0]} · 上游 v{version} · {message}"]
    if groups:
        lines.append("")
    for title, items in groups.items():
        if isinstance(items, list):
            items = str(len(items)) + (" " if items else "") + "、".join(f"`{p}`" for p in items)
        lines.append(f"- {title}　{items}")
    if groups:
        lines.extend(["", "各项可能重叠。仅静态比对，英文候选取自简单引号文本及名称、说明字段。",
                      "请复查适配文件并使用同版原版与中文版进行数值回归测试。"])
    latest = json.dumps({"version": version, "digest": digest, "status": status}, indent=2)
    lines.extend(["", "此任务不会修改稳定版本或执行候选包。未经人工审核批准不发布新程序。",
                  "", "### latest.json", "", "```json", latest, "```", ""])
    return "\n".join(lines), latest + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", type=Path, help="离线基准 ZIP")
    parser.add_argument("--candidate", type=Path, help="离线候选 ZIP")
    parser.add_argument("--compatibility", type=Path, default=ROOT/"compatibility.json")
    parser.add_argument("--summary", type=Path, help="输出 Markdown")
    parser.add_argument("--latest", type=Path, help="输出仅含版本、摘要、状态的 JSON")
    parser.add_argument("--strings", type=Path, help="仅供本机复核的新增英文候选")
    args = parser.parse_args()
    if bool(args.base) != bool(args.candidate):
        parser.error("离线核对需同时提供 --base 和 --candidate")
    try:
        pin = config(args.compatibility)
        result = compare(args.base, args.candidate, pin) if args.base else online(pin)
        summary, latest = report(pin, result)
        print(summary)
        if args.summary:
            args.summary.write_text(summary, encoding="utf-8")
        if args.latest:
            args.latest.write_text(latest, encoding="utf-8")
        if args.strings:
            args.strings.write_text("".join(s + "\n" for s in sorted(result[4])), encoding="utf-8")
    except (OSError, ValueError, KeyError, AttributeError, TypeError, BadZipFile,
            RuntimeError, ElementTree.ParseError) as exc:
        # Do not echo untrusted metadata, URLs or server content in CI commands.
        reason = str(exc) if type(exc) is ValueError else type(exc).__name__
        parser.error("检查失败，稳定版保持不变。 " + reason)


if __name__ == "__main__":
    main()
