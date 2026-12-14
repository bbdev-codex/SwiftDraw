#!/usr/bin/env python3
"""Compare prebuilt clients serially. Both clients always receive the same fixture."""
import argparse
import hashlib
import json
import math
import platform
from pathlib import Path
from statistics import median
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = ["Samples.bundle/" + name + ".svg" for name in (
    "chart", "p5.js", "bike", "base64-image", "marker-mid-chart", "filter-feDropShadow", "font-weight")]
SAMPLES += ["Tools/Corpus/Fixtures/" + name + ".svg" for name in (
    "badges/coverage", "diagrams/graphviz", "publication/chart", "text/international", "visual/filters")]


def run(client, case, repeats):
    result = json.loads(subprocess.check_output([client, case, str(repeats)], timeout=120))
    if (result["sample"] != case.name or result["inputBytes"] != case.stat().st_size
            or result["pdfBytes"] <= 0 or result["peakResidentBytes"] <= 0
            or min(result["width"], result["height"]) < 1 or max(result["width"], result["height"]) != 1024
            or any(len(result[k]) != repeats or not all(math.isfinite(x) and x >= 0 for x in result[k])
                   for k in ("parseMS", "drawMS", "repeatMS", "pdfMS"))):
        raise ValueError(f"Incomplete sample: {case}")
    return result


def report(path):
    records = json.loads(path.read_text())["samples"]
    print("| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for name, group in records.items():
        values = []
        for alias in ("base", "head"):
            trials = group[alias]
            values.append([median(r["parseMS"][0] + r["drawMS"][0] for r in trials)] +
                          [median(x for r in trials for x in r[k][1:])
                           for k in ("parseMS", "drawMS", "repeatMS", "pdfMS")] +
                          [median(r["peakResidentBytes"] / 2**20 for r in trials)])
        print("| " + name.split("/", 2)[-1].replace("Fixtures/", "") + " | "
              + " | ".join(f"{a:.3f} → {b:.3f}" for a, b in zip(*values)) + " |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New raw JSON file, or existing file to tabulate")
    parser.add_argument("--base", type=Path)
    parser.add_argument("--head", type=Path)
    parser.add_argument("--base-revision")
    parser.add_argument("--head-revision")
    parser.add_argument("--launches", type=int, default=3)
    parser.add_argument("--repeats", type=int, default=16)
    args = parser.parse_args()
    if not (args.base or args.head):
        report(args.output)
        return
    if not (args.base and args.head and args.base_revision and args.head_revision):
        parser.error("Supply both executables and both revisions")
    if args.output.exists() or args.launches < 1 or not 2 <= args.repeats <= 10000:
        parser.error("Choose a new output path, positive launches and at least two repeats per launch")
    clients = {"base": args.base.resolve(), "head": args.head.resolve()}
    if clients["base"].samefile(clients["head"]):
        parser.error("Use two distinct executables")
    samples = {}
    for name in SAMPLES:
        fixture = ROOT / name
        group = {"sha256": hashlib.sha256(fixture.read_bytes()).hexdigest(), "base": [], "head": []}
        for iteration in range(args.launches):
            for alias in (clients if iteration % 2 == 0 else reversed(clients)):
                group[alias].append(run(clients[alias], fixture, args.repeats))
        if len({(r["width"], r["height"]) for side in clients for r in group[side]}) != 1:
            raise ValueError(f"Inconsistent output dimensions: {name}")
        samples[name] = group
    output = {
        "base": args.base_revision, "head": args.head_revision,
        "host": platform.mac_ver()[0], "architecture": platform.machine(),
        "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
        "clientSHA256": hashlib.sha256(Path(__file__).with_name("main.swift").read_bytes()).hexdigest(),
        "launches": args.launches, "repeats": args.repeats, "samples": samples,
    }
    with args.output.open("x") as handle:
        json.dump(output, handle, separators=(",", ":"))
        handle.write("\n")
    report(args.output)


if __name__ == "__main__":
    main()
