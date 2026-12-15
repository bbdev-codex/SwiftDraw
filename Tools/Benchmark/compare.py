#!/usr/bin/env python3
"""Compare prebuilt clients serially. Both clients always receive the same fixture."""
import argparse
import hashlib
import json
import platform
from pathlib import Path
from statistics import median
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SAMPLES = ["Samples.bundle/" + name + ".svg" for name in (
    "chart", "p5.js", "bike", "base64-image", "marker-mid-chart", "filter-feDropShadow", "font-weight")]
SAMPLES += ["Tools/Corpus/Fixtures/" + name + ".svg" for name in (
    "badges/coverage", "diagrams/graphviz", "publication/chart", "text/international", "visual/filters")]
TIMINGS = ("parseMS", "drawMS", "repeatMS", "pdfMS")
CLIENT = Path(__file__).with_name("main.swift")


def unique_fields(pairs):
    fields = {}
    for key, value in pairs:
        if key in fields:
            raise ValueError(f"Duplicate JSON field: {key}")
        fields[key] = value
    return fields


def validate_trial(result, case, repeats):
    if not isinstance(result, dict) or result.get("sample") != case.name:
        raise ValueError(f"Expected a measurement of {case}")
    for field in ("inputBytes", "pdfBytes", "peakResidentBytes", "width", "height"):
        if type(result.get(field)) is not int or not 0 < result[field] < 2**63:
            raise ValueError(f"Invalid {field} for {case}")
    if result["inputBytes"] != case.stat().st_size or max(result["width"], result["height"]) != 1024:
        raise ValueError(f"Inconsistent input or bitmap size for {case}")
    for field in TIMINGS:
        values = result.get(field)
        # The client converts an unsigned 64-bit nanosecond interval to milliseconds.
        if (not isinstance(values, list) or len(values) != repeats
                or not all(type(x) in (int, float) and 0 <= x <= 2**64 / 1_000_000 for x in values)):
            raise ValueError(f"Invalid {field} for {case}")


def validate(data):
    if not isinstance(data, dict):
        raise ValueError("Expected a benchmark report")
    for key in ("base", "head", "host", "architecture", "xcode"):
        if not isinstance(data.get(key), str) or not data[key].strip():
            raise ValueError(f"Missing benchmark metadata: {key}")
    if data.get("clientSHA256") != hashlib.sha256(CLIENT.read_bytes()).hexdigest():
        raise ValueError("Benchmark client differs from this checkout")
    launches, repeats = data.get("launches"), data.get("repeats")
    if type(launches) is not int or launches < 1 or type(repeats) is not int or not 2 <= repeats <= 10000:
        raise ValueError("Invalid launch or repeat count")
    records = data.get("samples")
    if not isinstance(records, dict) or set(records) != set(SAMPLES):
        raise ValueError("Benchmark sample inventory differs from this checkout")
    for name, group in records.items():
        case = ROOT / name
        if not isinstance(group, dict) or group.get("sha256") != hashlib.sha256(case.read_bytes()).hexdigest():
            raise ValueError(f"Fixture differs from this checkout: {name}")
        dimensions = set()
        for side in ("base", "head"):
            trials = group.get(side)
            if not isinstance(trials, list) or len(trials) != launches:
                raise ValueError(f"Expected {launches} {side} launches for {name}")
            for trial in trials:
                validate_trial(trial, case, repeats)
                dimensions.add((trial["width"], trial["height"]))
        if len(dimensions) != 1:
            raise ValueError(f"Inconsistent output dimensions: {name}")


def run(client, case, repeats):
    raw = subprocess.check_output([client, case, str(repeats)], timeout=120)
    result = json.loads(raw, object_pairs_hook=unique_fields)
    validate_trial(result, case, repeats)
    return result


def report(path):
    data = json.loads(path.read_text(), object_pairs_hook=unique_fields)
    validate(data)
    print("| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for name, group in data["samples"].items():
        values = []
        for alias in ("base", "head"):
            trials = group[alias]
            values.append([median(r["parseMS"][0] + r["drawMS"][0] for r in trials)] +
                          [median(x for r in trials for x in r[k][1:]) for k in TIMINGS] +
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
        samples[name] = group
    output = {
        "base": args.base_revision, "head": args.head_revision,
        "host": platform.mac_ver()[0], "architecture": platform.machine(),
        "xcode": subprocess.check_output(["xcodebuild", "-version"], text=True).strip(),
        "clientSHA256": hashlib.sha256(CLIENT.read_bytes()).hexdigest(),
        "launches": args.launches, "repeats": args.repeats, "samples": samples,
    }
    validate(output)
    with args.output.open("x") as handle:
        json.dump(output, handle, separators=(",", ":"))
        handle.write("\n")
    report(args.output)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as error:
        raise SystemExit(str(error)) from None
