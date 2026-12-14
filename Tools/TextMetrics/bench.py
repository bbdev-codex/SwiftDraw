"""Measure long SVG label parsing, cache admission and rendering in a fresh macOS process."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import statistics
import subprocess
import tempfile
import time


def render(cli, source, destination):
    destination.unlink(missing_ok=True)
    start = time.monotonic_ns()
    result = subprocess.run(
        ["/usr/bin/time", "-l", str(cli), str(source), "--format", "png", "--output", str(destination)],
        check=True,
        capture_output=True,
        text=True,
        timeout=60,
        env={**os.environ, "LC_ALL": "C"},
    )
    elapsed = time.monotonic_ns() - start
    measurements = " ".join(result.stderr.split())
    return {
        "wallMilliseconds": round(elapsed / 1_000_000, 2),
        "userSeconds": float(re.search(r"([\d.]+) user", measurements)[1]),
        "maxResidentBytes": int(re.search(r"(\d+) maximum resident set size", measurements)[1]),
        "peakFootprintBytes": int(re.search(r"(\d+) peak memory footprint", measurements)[1]),
        "pngSHA256": hashlib.sha256(destination.read_bytes()).hexdigest(),
    }


def run(args, folder):
    source = folder / "sample.svg"
    destination = folder / "sample.png"
    rows = []
    if args.suite == "vertical":
        cases = (
            ("mixed", 'writing-mode="vertical-rl"', "A本"),
            ("isolated", 'writing-mode="vertical-rl" text-orientation="upright"', "ب"),
        )
    elif args.suite == "filtered":
        cases = (("plain", "", "V"), ("filtered", ' filter="url(#shift)"', "V"))
    else:
        cases = (("straight", "", "V"), ("rotate", 'rotate="15"', "V"))
    for mode, attributes, pattern in cases:
        for count in (128, 1024, 4096, 8192):
            # Fixed output size separates path construction from the cost of drawing more pixels.
            value = pattern * (count // len(pattern))
            if args.suite == "filtered":
                # Keep the surface fixed. Only the filtered group needs the label's bounds.
                body = (
                    '<filter id="shift" filterUnits="userSpaceOnUse" x="0" y="0" width="140" height="80">'
                    '<feOffset dx="1" dy="2"/></filter>'
                    f'<g{attributes}><text x="10" y="40">{value}</text></g>'
                )
            else:
                body = f'<text x="10" y="40" {attributes}>{value}</text>'
            source.write_text(
                f'<svg xmlns="http://www.w3.org/2000/svg" width="140" height="80">{body}</svg>',
                encoding="utf-8",
            )
            samples = [render(args.cli, source, destination) for _ in range(args.repetitions)]
            hashes = {sample.pop("pngSHA256") for sample in samples}
            if len(hashes) != 1:
                raise RuntimeError(f"PNG changed between repeated runs for {mode} at length {count}")
            rows.append({
                "mode": mode,
                "count": count,
                "pngSHA256": hashes.pop(),
                "median": {key: statistics.median(s[key] for s in samples) for key in samples[0]},
                "samples": samples,
            })
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path, help="path to swiftdrawcli")
    parser.add_argument("--suite", choices=("standard", "vertical", "filtered"), default="standard")
    parser.add_argument("--repetitions", type=int, default=3, choices=range(1, 16))
    arguments = parser.parse_args()
    if platform.system() != "Darwin":
        parser.error("the measurements require macOS /usr/bin/time -l")
    arguments.cli = arguments.cli.resolve(strict=True)
    with tempfile.TemporaryDirectory(prefix="text-metrics-") as work:
        print(json.dumps({
            "macOS": platform.mac_ver()[0],
            "architecture": platform.machine(),
            "cliSHA256": hashlib.sha256(arguments.cli.read_bytes()).hexdigest(),
            "measurements": run(arguments, Path(work)),
        }, indent=2))
