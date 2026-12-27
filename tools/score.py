"""Summarize a single device / build / sample group. Never infer HW from FPS."""
import csv
import math
import sys

HEADER = "device os build engine sample source run decoder first_ms seek_ms frames dropped".split()


def p95(values):
    return sorted(values)[math.ceil(len(values) * 0.95) - 1]


def score(rows):
    groups, runs, starts, seeks = set(), set(), [], []
    frames = drops = 0
    for index, row in enumerate(rows, 2):
        if None in row or any(not (row.get(key) or "").strip() for key in HEADER):
            raise ValueError(f"第 {index} 行字段缺失或多余")
        group = tuple(row[key].strip() for key in HEADER[:6])
        groups.add(group)
        run = int(row["run"])
        start, seek, total, lost = (int(row[k]) for k in HEADER[-4:])
        if run <= 0 or run in runs or min(start, seek, total) <= 0 or not 0 <= lost <= total:
            raise ValueError(f"第 {index} 行轮次重复或计数无效")
        if row["decoder"] != "hardware":
            raise ValueError(f"第 {index} 行未确认硬解")
        runs.add(run)
        starts.append(start)
        seeks.append(seek)
        frames += total
        drops += lost
    if len(groups) != 1 or len(runs) < 20:
        raise ValueError("每个文件只能有一个测试组，至少需要 20 次独立播放")
    group = groups.pop()
    source = group[-1]
    if source not in ("local", "smb"):
        raise ValueError("source 仅支持 local 或 smb")
    first, seek = p95(starts), p95(seeks)
    ok = first <= (1000 if source == "local" else 2000) and drops * 1000 < frames
    if source == "local":
        ok = ok and seek <= 500
    return ok, (f"{' / '.join(group)}　n={len(runs)}　首帧 P95={first} ms　"
                f"Seek P95={seek} ms　丢帧={drops}/{frames} ({drops/frames:.4%})")


def main(path):
    with open(path, newline="", encoding="utf-8-sig") as stream:
        reader = csv.DictReader(stream)
        if reader.fieldnames != HEADER:
            raise ValueError("列头须匹配 docs/runs.csv")
        passed, result = score(reader)
    print(result)
    print("性能数值通过" if passed else "性能数值未通过")
    return 0 if passed else 1


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1]))
    except (IndexError, OSError, ValueError) as exc:
        sys.exit(f"无法判定，{exc}")
