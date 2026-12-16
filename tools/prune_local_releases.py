"""Preview local PoB2-ZH full releases. Delete only verified surplus packages with --apply."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import re
import stat
import zlib
from xml.parsers.expat import ExpatError
from zipfile import BadZipFile, ZipFile


KEEP = 3
NUMBER = r"(0|[1-9][0-9]*)"
VERSION = re.compile(r"PoB2-ZH-" + r"\.".join([NUMBER] * 3))
APP = "PoB2-ZH.app"
SUMS = "SHA256SUMS.txt"
PLATFORMS = ("Windows-x64", "macOS-arm64")


def inventory(folder):
    """Do not follow links. Capture identities so new files are never deleted."""
    entries = {}

    def visit(path):
        s = path.lstat()
        if stat.S_ISDIR(s.st_mode) and not path.is_mount():
            for child in path.iterdir():
                visit(child)
        elif not stat.S_ISREG(s.st_mode) or s.st_nlink != 1:
            raise ValueError(f"链接、挂载点或特殊文件 {path.name}")
        entries[path] = (s.st_dev, s.st_ino, s.st_mode, s.st_size, s.st_mtime_ns)

    visit(folder)
    return entries


def checksums(path):
    result = {}
    for line in path.read_text(encoding="ascii").splitlines():
        m = re.fullmatch(r"([0-9a-f]{64})  (.+)", line)
        if not m or m[2] in result:
            raise ValueError(f"无效的摘要清单 {path.name}")
        result[m[2]] = m[1]
    return result


def verify(folder):
    entries = inventory(folder)
    if not folder.is_dir():
        raise ValueError("版本目录无效")
    archives = {f"{folder.name}-{p}.zip" for p in PLATFORMS}
    installers = {f"Installers/PoB2-ZH-{p}.zip" for p in PLATFORMS}
    expected = archives | installers
    if (folder / f"{folder.name}-source.zip").exists():
        expected.add(f"{folder.name}-source.zip")
    sums = checksums(folder / SUMS)
    if sums.keys() != expected or checksums(folder / "Installers" / SUMS) != {
            Path(name).name: sums[name] for name in installers}:
        raise ValueError("不完整或未知的包清单")
    allowed = expected | {SUMS, f"Installers/{SUMS}", "使用说明.md", "使用与验证说明.md", ".DS_Store"}
    for path in entries:
        name = path.relative_to(folder).as_posix()
        if name.startswith(APP + "/") or name in {".", APP, "Installers"}:
            continue
        if name not in allowed or not path.is_file():
            raise ValueError(f"额外文件或目录 {name}")
    for name in expected:
        digest = hashlib.sha256()
        with (folder / name).open("rb") as f:
            for block in iter(lambda: f.read(1024 * 1024), b""):
                digest.update(block)
        if digest.hexdigest() != sums[name]:
            raise ValueError(f"校验失败 {name}")
    info = plistlib.loads((folder / APP / "Contents/Info.plist").read_bytes())
    if not isinstance(info, dict) or info.get("CFBundleShortVersionString") != folder.name.removeprefix("PoB2-ZH-"):
        raise ValueError("应用版本与目录不符")
    # Compare the installed application to the checksummed distribution. Never
    # delete a modified component, additional directory or local save inside it.
    with ZipFile(folder / f"{folder.name}-macOS-arm64.zip") as z:
        files = {i.filename: i for i in z.infolist()
                 if not i.is_dir() and i.filename.startswith(APP + "/")}
    dirs = {parent.as_posix() for name in files for parent in Path(name).parents}
    for path in entries:
        name = path.relative_to(folder).as_posix()
        if not name.startswith(APP + "/"):
            continue
        if path.is_dir() and name in dirs:
            continue
        if name not in files or not path.is_file():
            raise ValueError(f"应用内额外内容 {name}")
        item = files.pop(name)
        if path.stat().st_size != item.file_size or zlib.crc32(path.read_bytes()) != item.CRC:
            raise ValueError(f"应用内文件有更改 {name}")
    if files:
        raise ValueError("应用内容不完整")
    return entries


def prune(root, apply=False):
    root = root.absolute()
    if root.name != "releases" or root.resolve(strict=True) != root or not root.is_dir():
        raise ValueError("请传入本机 releases 目录的真实路径")
    versions = []
    for folder in root.iterdir():
        m = VERSION.fullmatch(folder.name)
        if m:
            versions.append((tuple(map(int, m.groups())), folder))
    kept = blocked = 0
    for _, folder in sorted(versions, reverse=True):
        try:
            entries = verify(folder)
            if kept < KEEP:
                kept += 1
                print("保留", folder.name)
                continue
            if apply:
                if inventory(folder) != entries:
                    raise ValueError("目录在校验时有变化")
                # Children precede their parents. No recursive delete or globs.
                for path, meta in entries.items():
                    if stat.S_ISDIR(meta[2]):
                        path.rmdir()
                    else:
                        path.unlink()
            print("已清理" if apply else "可清理", folder.name)
        except (OSError, ValueError, BadZipFile, ExpatError, plistlib.InvalidFileException) as e:
            print("保留待检查", folder.name, str(e))
            blocked += 1
    return blocked


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="按版本号保留最近三个校验通过的本地正式版。默认只预览。")
    parser.add_argument("root", type=Path, help="项目的 releases 目录")
    parser.add_argument("--apply", action="store_true", help="实际清理已核验的多余版本")
    args = parser.parse_args()
    try:
        raise SystemExit(int(bool(prune(args.root, args.apply))))
    except (OSError, ValueError) as e:
        parser.error(str(e))
