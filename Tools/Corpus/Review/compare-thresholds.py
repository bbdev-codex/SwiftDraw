#!/usr/bin/env python3
"""Pair two complete Samples.bundle comparisons that differ only in scoring sensitivity."""

import argparse
import csv
from hashlib import sha256
import json
from pathlib import Path
import sys


def inventory(directory, suffix):
    return {p.relative_to(directory).with_suffix("").as_posix(): sha256(p.read_bytes()).digest()
            for p in directory.rglob("*" + suffix)}


def read(directory):
    report = json.loads((directory / "compare.json").read_bytes())
    threshold = report.pop("channelThreshold")
    report.pop("generated")
    rows = report.pop("results")
    by_name = {row["name"]: row for row in rows}
    if not rows or len(rows) != len(by_name):
        raise ValueError("Empty or duplicate sample names")
    files = {"svg": inventory(directory / "svg", ".svg")}
    if set(by_name) != files["svg"].keys():
        raise ValueError("The input list differs from the results")
    for role in ("base", "head", "webkit", "resvg"):
        files[role] = inventory(directory / role, ".png")
        if set(by_name) - {"invalid"} != files[role].keys():
            raise ValueError(f"Missing or unexpected {role} output")
    for name, row in by_name.items():
        status = "failed" if name == "invalid" else "rendered"
        if row.get("baseStatus") != status or row.get("headStatus") != status:
            raise ValueError(f"Unexpected rendering status for {name}")
    return report, threshold, by_name, files


def compare(standard, sensitive, samples):
    first, default, rows, files = read(standard)
    second, strict, others, other_files = read(sensitive)
    if first != second or (default, strict) != (32, 8):
        raise ValueError("Expected the same configuration at thresholds 32 and 8")
    if files != other_files:
        raise ValueError("Inputs or PNGs differ between the two runs")
    if files["svg"] != inventory(samples, ".svg"):
        raise ValueError("The comparisons do not cover the supplied Samples.bundle")
    keys = ("base", "head", "baseResvg", "headResvg", "webkitResvg", "category", "baseVerdict", "headVerdict")
    output = [["name", "pixelsChanged", *[f"{k}{t}" for t in (default, strict) for k in keys]]]
    for name in sorted(rows):
        left = rows[name]
        right = others[name]
        if left.get("pixelsChanged") != right.get("pixelsChanged"):
            raise ValueError(f"Different changed-pixel counts for {name}")
        scores = [r[k] if name != "invalid" else r.get(k, "-") for r in (left, right) for k in keys]
        output.append([name, left.get("pixelsChanged", "-"), *scores])
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("standard", type=Path)
    parser.add_argument("sensitive", type=Path)
    parser.add_argument("--samples", type=Path, default=Path(__file__).resolve().parents[3] / "Samples.bundle")
    args = parser.parse_args()
    output = compare(args.standard, args.sensitive, args.samples)
    csv.writer(sys.stdout, delimiter="\t", lineterminator="\n").writerows(output)
