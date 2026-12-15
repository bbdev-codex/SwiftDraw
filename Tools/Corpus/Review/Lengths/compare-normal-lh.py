#!/usr/bin/env python3
# SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
"""Compare the widths of 1lh bars at normal line height. Run all captures on the same host.

With just OUT, write the SVG and its grid definition. For a comparison provide all
three sources, each either a saved PNG or a local executable. Only explicit executable
options run renderers. ImageMagick 7 composites each capture onto white.

  python3 compare-normal-lh.py run --webkit-render "$webkit" --old-cli "$old" --native-cli "$native"
  python3 compare-normal-lh.py replay --webkit-png run/webkit.png --old-png run/old.png --native-png run/native.png

Measurements are in CSS pixels. Each ink unit in cells.tsv represents 1/510 px.
The summary counts absolute errors >= 2 px and compares each pair of absolute
errors. The grid measures geometry. It cannot identify a substituted font.
"""

import argparse
import json
from pathlib import Path
import struct
import subprocess
import sys


FAMILIES = ("serif", "Times", "sans-serif", "Helvetica", "Arial", "Courier", "monospace",
            "Noto Sans", "Georgia", "Menlo", "system-ui", "PingFang SC", "Apple Color Emoji")
SIZES = (8, 10, 12, 13, 14, 16, 17, 18, 20, 24, 27, 30, 32, 36, 40, 48, 64, 80)
PITCH = 148
WIDTH, HEIGHT = len(FAMILIES) * PITCH, len(SIZES) * 6
SCALE = 2
UNIT = 255 * SCALE
ROLES = ("webkit", "old", "native")


def grid():
    lines = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}">']
    for x, family in enumerate(FAMILIES):
        lines.append(f'  <g font-family="{family}" transform="translate({x * PITCH} 0)">')
        for y, size in enumerate(SIZES):
            lines.append(f'    <rect y="{y * 6}" font-size="{size}" width="1lh" height="4"/>')
        lines.append('  </g>')
    return "\n".join(lines + ["</svg>", ""])


def measure(red):
    width = WIDTH * SCALE
    if len(red) != width * HEIGHT * SCALE:
        raise ValueError("incomplete raster")
    if red.count(255) == len(red):
        raise ValueError("blank grid")
    cells = {}
    for y, size in enumerate(SIZES):
        start = y * 12 * width
        rows = [red[start + i * width:start + (i + 1) * width] for i in range(12)]
        if rows[:8] != [rows[3]] * 8 or rows[8:] != [b"\xff" * width] * 4:
            raise ValueError(f"incorrect bar height or nonwhite gutter at {size}px")
        for x, family in enumerate(FAMILIES):
            # Sample y * 12 + 3 at 2x. Integrate the partial right edge without thresholding.
            bar = rows[3][x * PITCH * SCALE:(x + 1) * PITCH * SCALE]
            if bar[0] != 0 or bar[-1] != 255 or any(a > b for a, b in zip(bar, bar[1:])):
                raise ValueError(f"missing, clipped or interrupted bar for {family} at {size}px")
            cells[family, size] = sum(255 - r for r in bar)
    return cells


def read_png(data):
    if len(data) < 24 or data[:16] != b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR":
        raise ValueError("expected a PNG")
    dimensions = struct.unpack(">II", data[16:24])
    if dimensions != (WIDTH * SCALE, HEIGHT * SCALE):
        raise ValueError(f"expected {WIDTH * SCALE}x{HEIGHT * SCALE}, got {dimensions[0]}x{dimensions[1]}")
    rgb = subprocess.check_output(
        ["magick", "png:-", "-background", "white", "-alpha", "remove", "-alpha", "off", "-depth", "8", "rgb:-"],
        input=data, timeout=30)
    if not rgb[::3] == rgb[1::3] == rgb[2::3]:
        raise ValueError("expected grayscale coverage on white")
    return measure(rgb[::3])


def capture(out, role, png, executable):
    target = out / f"{role}.png"
    if png:
        data = png.read_bytes()
        cells = read_png(data)
        target.write_bytes(data)
        return cells
    if role == "webkit":
        options = [target, "--size", f"{WIDTH}x{HEIGHT}", "--scale", str(SCALE)]
    else:
        options = ["--format", "png", "--scale", f"{SCALE}x", "--output", target]
    subprocess.run([executable.resolve(), out / "grid.svg", *options], check=True, timeout=90, stdout=sys.stderr)
    return read_png(target.read_bytes())


def report(webkit, old, native):
    raw = ["family\tfont_px\twebkit_ink\told_ink\tnative_ink\twebkit_px\told_px\tnative_px\told_abs_px\tnative_abs_px"]
    summary = ["family\tcells\told_mae_px\tnative_mae_px\told_max_px\tnative_max_px\told_ge2\tnative_ge2"
               "\timproved\tequal\tworse"]
    all_pairs = []
    for family in FAMILIES:
        pairs = []
        for size in SIZES:
            ref, before, after = (source[family, size] for source in (webkit, old, native))
            errors = abs(before - ref), abs(after - ref)
            pairs.append(errors)
            pixels = "\t".join(f"{value / UNIT:.6f}" for value in (ref, before, after, *errors))
            raw.append(f"{family}\t{size}\t{ref}\t{before}\t{after}\t{pixels}")
        summary.append(summarize(family, pairs))
        all_pairs.extend(pairs)
    summary.append(summarize("ALL", all_pairs))
    return "\n".join(raw) + "\n", "\n".join(summary) + "\n"


def summarize(family, pairs):
    fields = [family, str(len(pairs))]
    columns = tuple(zip(*pairs))
    fields.extend(f"{sum(values) / (UNIT * len(values)):.6f}" for values in columns)
    fields.extend(f"{max(values) / UNIT:.6f}" for values in columns)
    fields.extend(str(sum(e >= 2 * UNIT for e in values)) for values in columns)
    fields.extend([str(sum(a > b for a, b in pairs)), str(sum(a == b for a, b in pairs)),
                   str(sum(a < b for a, b in pairs))])
    return "\t".join(fields)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("out", metavar="OUT", type=Path, help="new or empty output directory")
    for role in ROLES:
        group = parser.add_mutually_exclusive_group()
        group.add_argument(f"--{role}-png", type=Path)
        flag = "--webkit-render" if role == "webkit" else f"--{role}-cli"
        group.add_argument(flag, dest=f"{role}_tool", type=Path, metavar="EXECUTABLE")
    args = parser.parse_args()
    sources = [(getattr(args, f"{role}_png"), getattr(args, f"{role}_tool")) for role in ROLES]
    count = sum(any(pair) for pair in sources)
    if count not in (0, len(ROLES)):
        parser.error("provide a source for each of webkit, old and native, or none to generate the grid")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    if any(out.iterdir()):
        parser.error("use a new or empty output directory")
    (out / "grid.svg").write_text(grid(), encoding="utf-8", newline="\n")
    spec = json.dumps({"families": FAMILIES, "sizes": SIZES}, separators=(",", ":"))
    (out / "grid.json").write_text(spec + "\n", encoding="utf-8", newline="\n")
    if count:
        runs = []
        for role, pair in zip(ROLES, sources):
            try:
                runs.append(capture(out, role, *pair))
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                parser.error(f"{role} capture failed ({error})")
        cells, summary = report(*runs)
        (out / "cells.tsv").write_text(cells, encoding="utf-8", newline="\n")
        (out / "summary.tsv").write_text(summary, encoding="utf-8", newline="\n")
        print(summary, end="")


if __name__ == "__main__":
    main()
