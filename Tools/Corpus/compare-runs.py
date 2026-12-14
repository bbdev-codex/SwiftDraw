#!/usr/bin/env python3
"""Compare two saved swiftdraw-diff scores.json reports and preserve the cases that need review."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path


def load(folder):
    report = json.loads((folder / "scores.json").read_text(encoding="utf-8"))
    files = {item["name"]: item for item in report["results"]}
    if not files or len(files) != len(report["results"]):
        raise ValueError(f"Missing or duplicate file names in {folder}")
    for name in files:
        if Path(name).is_absolute() or ".." in Path(name).parts:
            raise ValueError(f"Unexpected file name in {folder}")
    return report, files


def paired(base, head):
    # Keep reference results fixed. A different CLI fallback, OS, display scale or
    # reference render can otherwise make a change look like an improvement.
    before, left = load(base)
    after, right = load(head)
    for key in ("os", "engine", "resvg", "fontSmoothing", "scale", "match", "textReference"):
        if before.get(key) != after.get(key):
            raise ValueError(f"Reports differ in {key}")
    if not after.get("resvg"):
        raise ValueError("Two reference renderers are required")
    if left.keys() != right.keys():
        raise ValueError("Reports cover different files")
    for name, old in left.items():
        new = right[name]
        for key in ("size", "text", "resvgSource", "webkitResvg"):
            if old.get(key) != new.get(key):
                raise ValueError(f"{name} differs in {key}")
        for group, ext, score in (("svg", ".svg", None), ("resvg", ".png", "resvg"), ("webkit", ".png", "score")):
            path = Path(group) / (name + ext)
            a, b = base / path, head / path
            if score and not a.exists() and not b.exists():
                if any(key in old or key in new for key in (score, "webkitResvg")):
                    raise ValueError(f"Missing reference {path}")
                continue
            if a.read_bytes() != b.read_bytes():
                raise ValueError(f"Different inputs or reference images at {path}")
    return left, right, after["match"] / 100


def classify(item, limit):
    if item["status"] != "scored":
        return "no output"
    if "score" not in item or "resvg" not in item:
        return "one reference"
    if min(item["score"], item["resvg"]) < limit:
        return "match"
    if item["webkitResvg"] < limit:
        return "references agree"
    return "all differ"


def matched(item, limit):
    return any(item[key] < limit for key in ("score", "resvg") if key in item)


def farther(old, new):
    changes = [new[k] - old[k] for k in ("score", "resvg") if k in old and k in new]
    return bool(changes and max(changes) > .005 and min(changes) >= -.005)


def percent(item, key):
    return f"{item[key] * 100:.3f}" if key in item else "-"


def summarize(files, limit):
    def score(key):
        values = [item[key] for item in files.values() if key in item]
        return f"{sum(value < limit for value in values)}/{len(values)}"

    print(f"WebKit {score('score')}   resvg {score('resvg')}   "
          f"either {sum(matched(row, limit) for row in files.values())}/{len(files)}")
    print(dict(sorted(Counter(classify(row, limit) for row in files.values()).items())))


def compare(base, head, output):
    before, after, limit = paired(base, head)
    summarize(before, limit)
    summarize(after, limit)
    table = []
    for name in sorted(before):
        old, new = before[name], after[name]
        a, b = classify(old, limit), classify(new, limit)
        flag = farther(old, new)
        if a != "references agree" and b == "match" and not flag:
            continue
        table.append([name, a, b, "yes" if flag else "-",
                      percent(old, "score"), percent(new, "score"),
                      percent(old, "resvg"), percent(new, "resvg"), percent(new, "webkitResvg")])
    print("Changes in cases for which the references agreed and the baseline differed")
    print(dict(sorted(Counter(row[2] for row in table if row[1] == "references agree").items())))
    print(f"{len(table)} cases for review, including {sum(row[3] == 'yes' for row in table)} farther from a reference")
    if output:
        with output.open("x", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
            writer.writerow(["file", "base", "candidate", "farther", "base WebKit %", "candidate WebKit %",
                             "base resvg %", "candidate resvg %", "WebKit vs resvg %"])
            writer.writerows(table)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path, help="baseline report directory including SVGs and reference images")
    parser.add_argument("head", type=Path, help="candidate report directory")
    parser.add_argument("--out", type=Path, help="new TSV file for the cases that need inspection")
    args = parser.parse_args()
    try:
        compare(args.base, args.head, args.out)
    except (KeyError, OSError, ValueError) as error:
        parser.error(str(error))
