import unittest
from score import HEADER, score


def fixture():
    return [dict(zip(HEADER, ["tv", "v1", "b1", "mpv", "S1", "local", str(i),
                              "hardware", "1000", "500", "10000", "9"]))
            for i in range(1, 21)]


class ScoreTest(unittest.TestCase):
    def test_nearest_rank_and_thresholds(self):
        rows = fixture()
        rows[-1]["first_ms"] = "1001"
        self.assertTrue(score(rows)[0])
        rows[-2]["first_ms"] = "1001"
        self.assertFalse(score(rows)[0])
        for row in rows:
            row["source"] = "smb"
        self.assertTrue(score(rows)[0])
        for row in rows:
            row["dropped"] = "10"
        self.assertFalse(score(rows)[0])  # Exactly 0.1% fails.

    def test_invalid_measurements_never_pass(self):
        with self.assertRaises(ValueError):
            score(fixture()[:-1])
        for key, value in [("run", "2"), ("device", "other"), ("decoder", "unknown"),
                           ("engine", "vlc"), ("frames", "0"), ("dropped", "-1")]:
            with self.subTest(key=key):
                rows = fixture()
                rows[0][key] = value
                with self.assertRaises(ValueError):
                    score(rows)
