#!/usr/bin/env python3
"""Compare two saved swiftdraw-diff scores.json reports and preserve the cases that need review."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path


def unique_fields(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate JSON field {key}")
        result[key] = value
    return result


def load(folder):
    with (folder / "scores.json").open(encoding="utf-8") as stream:
        report = json.load(stream, object_pairs_hook=unique_fields)
    if not isinstance(report, dict) or not isinstance(report.get("results"), list) or not report["results"]:
        raise ValueError(f"Expected a nonempty scores report in {folder}")

    # Before --channel-threshold existed, every report used 32. Explicit null
    # or false is invalid, and zero is a valid threshold in its own right.
    threshold = report.setdefault("channelThreshold", 32)
    if type(threshold) is not int or not 0 <= threshold <= 32:
        raise ValueError(f"Invalid channelThreshold in {folder}")
    for key in ("os", "engine", "resvg"):
        if not isinstance(report.get(key), str) or not report[key].strip():
            raise ValueError(f"Missing or invalid {key} in {folder}")
    if report.get("textReference") != "resvg":
        raise ValueError(f"Expected textReference resvg in {folder}")
    if type(report.get("fontSmoothing")) is not bool:
        raise ValueError(f"Invalid fontSmoothing in {folder}")
    if type(report.get("scale")) is not int or report["scale"] not in (1, 2, 3):
        raise ValueError(f"Invalid scale in {folder}")
    if type(report.get("match")) not in (int, float) or not 0 < report["match"] <= 100:
        raise ValueError(f"Invalid match in {folder}")

    files = {}
    for item in report["results"]:
        name = item.get("name") if isinstance(item, dict) else None
        if (not isinstance(name, str) or not name.strip() or Path(name).is_absolute()
                or any(part in ("", ".", "..") for part in name.split("/"))):
            raise ValueError(f"Unexpected file name {name!r} in {folder}")
        if name in files:
            raise ValueError(f"Duplicate file name {name} in {folder}")
        files[name] = item
    return report, files


def validate_scores(folder, item):
    """Return the set of usable references, independently of SwiftDraw success."""
    name, status = item["name"], item.get("status")
    if status not in ("scored", "no-reference", "swiftdraw-failed"):
        raise ValueError(f"Unknown status for {name} in {folder}")
    scores = {"score", "resvg", "webkitResvg"} & item.keys()
    for key in scores:
        if type(item[key]) not in (int, float) or not 0 <= item[key] <= 1:
            raise ValueError(f"Invalid {key} for {name} in {folder}")
    if scores or "size" in item:
        size = item.get("size")
        if not isinstance(size, dict) or any(
                type(size.get(k)) is not int or size[k] <= 0 for k in ("width", "height")):
            raise ValueError(f"Invalid size for {name} in {folder}")
    if "text" in item and type(item["text"]) is not bool:
        raise ValueError(f"Invalid text flag for {name} in {folder}")

    # A reference can fail to load even if its PNG exists. A SwiftDraw
    # failure still leaves an independent WebKit vs resvg score.
    errors = item.get("errors", {})
    if not isinstance(errors, dict):
        raise ValueError(f"Invalid errors for {name} in {folder}")
    available = {key for group, key in (("webkit", "score"), ("resvg", "resvg"))
                 if group not in errors and (folder / group / (name + ".png")).is_file()}
    if ("resvg" in available or "resvgSource" in item) and item.get("resvgSource") not in ("cli", "png"):
        raise ValueError(f"Invalid resvgSource for {name} in {folder}")
    expected = available.copy() if status == "scored" else set()
    if len(available) == 2:
        expected.add("webkitResvg")
    if (scores != expected or (status == "scored" and not available)
            or (status == "no-reference" and available)):
        raise ValueError(f"Scores inconsistent with status or reference PNGs for {name} in {folder}")
    return available


def paired(base, head):
    # Keep reference results fixed. A different CLI fallback, OS, display scale or
    # reference render can otherwise make a change look like an improvement.
    before, left = load(base)
    after, right = load(head)
    # Include future scoring options by default. Only the run identity and
    # the results themselves may change.
    for key in sorted((before.keys() | after.keys()) - {"results", "generated", "swiftdraw"}):
        if key not in before or key not in after or before[key] != after[key]:
            raise ValueError(f"Reports differ in {key}")
    if left.keys() != right.keys():
        raise ValueError("Reports cover different files")
    for name, old in left.items():
        new = right[name]
        for key in ("size", "text", "resvgSource", "webkitResvg"):
            if old.get(key) != new.get(key):
                raise ValueError(f"{name} differs in {key}")
        if validate_scores(base, old) != validate_scores(head, new):
            raise ValueError(f"{name} differs in available references")
        for group, ext in (("svg", ".svg"), ("resvg", ".png"), ("webkit", ".png")):
            path = Path(group) / (name + ext)
            a, b = base / path, head / path
            if group != "svg" and not a.exists() and not b.exists():
                continue
            if a.read_bytes() != b.read_bytes():
                raise ValueError(f"Different inputs or reference images at {path}")
    return left, right, after["match"] / 100


def classify(item, limit):
    if item["status"] == "no-reference":
        return "no reference"
    if item["status"] == "swiftdraw-failed":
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
