import hashlib
import json
import unittest

from zh_words import build, check_revision


def make(words, revision=1):
    return build(json.dumps({"revision": revision, "words": words}))


class FeedTests(unittest.TestCase):
    def test_protocol(self):
        data = make({"Options": "偏好设置", "Gain +2.5%": "获得 +2.5%"})
        body = "Gain +2.5%\t获得 +2.5%\nOptions\t偏好设置\n".encode()
        self.assertEqual(data, b"POB2-ZH/1\t0.28.0-zh.1\t1\t" +
                         hashlib.sha256(body).hexdigest().encode() + b"\n" + body)
        self.assertEqual(make({}).split(b"\n", 1)[1], b"")

    def test_schema(self):
        for source in (
            '[]', '{}', '{"revision":1,"words":[]}', '{"revision":1,"words":{},"url":"x"}',
            '{"revision":1,"words":{"X":"甲","X":"乙"}}',
            '{"revision":1,"revision":2,"words":{}}',
        ):
            with self.subTest(source=source), self.assertRaises(ValueError):
                build(source)
        for revision in (True, 0, -1, 1000000000, "1", 1.5):
            with self.subTest(revision=revision), self.assertRaises(ValueError):
                make({}, revision)

    def test_reject_invalid_pairs(self):
        for key, value in (
            ("", "甲"), ("123", "甲123"), ("甲", "乙"), (" X", "甲"), ("X", "甲 "),
            ("X\n", "甲"), ("X", "甲\t乙"), ("X", "甲\0乙"), ("X", "甲\u202e乙"),
            ("A^B", "甲"), ("X", "^xFFFFFF甲"), ("A://B", "甲"), ("X", "甲://乙"),
            ("X", ""), ("X", "abc"), ("X", "甲🧪"), ("X", None),
            ("A" * 1025, "甲"), ("X", "甲" * 342), ("Gain +5%", "获得 5%"),
            ("Gain 2.50%", "获得 2.50"), ("A 1 to 2", "甲 2 至 1"),
        ):
            with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                make({key: value})

    def test_limits(self):
        make({"X" * 1024: "甲" * 341 + "."}, revision=999999999)
        words = {f"K{i}": f"甲{i}" for i in range(2048)}
        make(words)
        with self.assertRaises(ValueError):
            make(dict(words, Extra="甲"))
        with self.assertRaises(ValueError):
            make({k: v + "乙" * 50 for k, v in words.items()})

    def test_revision(self):
        one = make({"X": "甲"})
        two = make({"X": "乙"}, 2)
        check_revision(one, one)
        check_revision(two, one)
        check_revision(make({}, 3), two)
        for candidate, previous in (
            (one, two), (make({}, 2), two), (two, one[:-1]),
            (two, one.replace(b"-zh.", b"-other.")), (two, b""),
        ):
            with self.subTest(previous=previous), self.assertRaises(ValueError):
                check_revision(candidate, previous)


if __name__ == "__main__":
    unittest.main()
