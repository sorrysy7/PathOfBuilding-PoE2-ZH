"""Build the bounded, text-only translation feed consumed by the Lua client."""
import argparse
import hashlib
import json
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
CLIENT = "0.26.0-zh.3"
SOURCE = ROOT / "hotfix" / f"{CLIENT}.json"
PREFIX = f"POB2-ZH/1\t{CLIENT}\t".encode("ascii")
GLYPHS = frozenset("".join(re.findall(
    r'"([^"]+)"', (ROOT / "overlay/ZhCN/Glyphs.lua").read_text(encoding="utf-8")
)))
NUMBERS = re.compile(r"[+-]?[0-9]+(?:\.[0-9]+)?%?")


def unique_fields(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise ValueError(f"键名重复 {key!r}")
        obj[key] = value
    return obj


def validate_pair(key, value):
    for text in (key, value):
        if not isinstance(text, str) or not text or text != text.strip():
            raise ValueError("词条必须为非空字符串，首尾不能有空白")
        if len(text.encode("utf-8")) > 1024 or "^" in text or "://" in text:
            raise ValueError("词条超过 1024 字节，或含有 ^ 或 ://")
    if not re.fullmatch(r"[ -~]+", key) or not re.search(r"[A-Za-z]", key):
        raise ValueError("原文只允许可打印 ASCII，至少含一个英文字母")
    if not re.search(r"[\u4e00-\u9fff]", value):
        raise ValueError("译文至少需要一个汉字")
    for char in value:
        if not (" " <= char <= "~" or char in GLYPHS):
            raise ValueError(f"字形表不支持 U+{ord(char):04X}")
    if NUMBERS.findall(key) != NUMBERS.findall(value):
        raise ValueError("译文应原样保留数值、正负号、百分号及其顺序")


def build(source):
    doc = json.loads(source, object_pairs_hook=unique_fields)
    if not isinstance(doc, dict) or set(doc) != {"revision", "words"}:
        raise ValueError("JSON 顶层必须且只能包含 revision 和 words")
    rev, words = doc["revision"], doc["words"]
    if type(rev) is not int or not 1 <= rev <= 999999999:
        raise ValueError("revision 必须为 1 至 999999999 的整数")
    if not isinstance(words, dict) or len(words) > 2048:
        raise ValueError("words 必须是至多 2048 个键值对的对象")
    body = bytearray()
    for key, value in sorted(words.items()):
        try:
            validate_pair(key, value)
        except ValueError as error:
            raise ValueError(f"{key!r}，{error}") from error
        body.extend(f"{key}\t{value}\n".encode("utf-8"))
    result = PREFIX + f"{rev}\t{hashlib.sha256(body).hexdigest()}\n".encode("ascii") + body
    if len(result) > 262144:
        raise ValueError("更新文件超过 256 KiB")
    return result


def check_revision(new, previous):
    """Permit a retry of identical bytes, never reuse a revision for other data."""
    header, sep, body = previous.partition(b"\n")
    if not sep or not header.startswith(PREFIX):
        raise ValueError("已发布文件的协议或客户端版本不匹配")
    old, _, digest = header[len(PREFIX):].partition(b"\t")
    if not re.fullmatch(rb"[1-9][0-9]{0,8}", old) or digest != hashlib.sha256(body).hexdigest().encode("ascii"):
        raise ValueError("已发布文件的修订号或摘要无效")
    if new != previous and int(new.split(b"\t", 3)[2]) <= int(old):
        raise ValueError(f"请将 revision 调高到 {int(old)} 以上。恢复内置词库时也要递增修订号")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE, help="词条 JSON")
    parser.add_argument("--previous", type=Path, help="已发布的同版客户端 TXT")
    parser.add_argument("--output", type=Path, help="写入 TXT，省略时只校验")
    args = parser.parse_args()
    try:
        feed = build(args.source.read_text(encoding="utf-8"))
        if args.previous:
            check_revision(feed, args.previous.read_bytes())
        if args.output:
            args.output.write_bytes(feed)
    except (ValueError, OSError) as error:
        parser.error(str(error))
    revision = int(feed.split(b"\t", 3)[2])
    count = feed.count(b"\n") - 1
    print(f"{CLIENT} r{revision} · {count} 个词条 · {len(feed)} 字节")


if __name__ == "__main__":
    main()
