#!/usr/bin/env python3
"""Generate the intact and damaged PNG controls in RESULTS.md.

Pass a new output directory. Render its svg directory at 2× with
--filter-downsampling 4 and --regions pointing to its regions.json.
The 100 × 60 CLI inputs use the same dimensions as diagnostic-controls.py.
"""
import argparse
import base64
import hashlib
import json
import re
from pathlib import Path


FRAME = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="60">'


def data_url(mime, payload):
    return f"data:{mime};base64," + base64.b64encode(payload).decode("ascii")


def variants():
    path = Path(__file__).resolve().parents[2] / "SwiftDraw/Tests/LayerTree/LayerTree.FilterImageTests.swift"
    match = re.search(r'static let png =\s*"(data:image/png;base64,[^"]+)"', path.read_text(encoding="utf-8"))
    if not match:
        raise ValueError(f"Missing 16 × 16 palette PNG in {path}")
    url = match.group(1)
    image = base64.b64decode(url.split(",", 1)[1], validate=True)
    if hashlib.sha256(image).hexdigest() != "3fa4340148dd5024e3bf03064dd4d71a9fe97e4fd3c3049fc0758f57c35ba36e":
        raise ValueError("Check the source PNG and expected palette before regenerating")
    # Match SVGRasterLimitsTests. Keep the dimensions but break the compression method.
    damaged = bytearray(image)
    damaged[image.index(b"IDAT") + 4] = 0
    return [("valid", url), ("unreadable", data_url("image/png", damaged))]


def check(label, rect, color, matte="white"):
    return {"label": label, "rect": rect, "color": color, "matte": matte, "tolerance": 2, "coverage": [100, 100]}


def colored(x):
    points = [(4, 4), (9, 4), (6, 7), (11, 7), (4, 10), (9, 10)]
    center = [
        check(f"Blue at {x} + ({u}, {v})", [x + 2 * u, 14 + 2 * v, 2, 2], "#0000ff")
        for u, v in points
    ]
    edges = [(15, 17), (15, 41), (3, 29), (27, 29)]
    border = [check(f"Green at ({x + u}, {y})", [x + u, y, 2, 2], "#18d03f") for u, y in edges]
    return center + border


def clear(x):
    return [
        check(f"Clear at {x} on {matte}", [x, 14, 32, 32], color, matte)
        for matte, color in [("white", "#ffffff"), ("black", "#000000")]
    ]


def filtered(sequence):
    return (
        '<defs><filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="60">'
        f'{sequence}</filter></defs><rect width="100" height="60" fill="red" filter="url(#f)"/>'
    )


def generate(directory):
    directory.mkdir(parents=True)
    images = directory / "svg"
    images.mkdir()
    cases = {}

    def add(name, content, checks):
        (images / f"{name}.svg").write_bytes((FRAME + content + "</svg>\n").encode())
        cases[name] = {"size": [100, 60], "checks": checks}

    for label, url in variants():
        attrs = f'width="32" height="32" href="{url}"'
        tile = colored if label == "valid" else clear
        both = tile(10) + tile(58)
        two = "".join(f'<image x="{x}" y="14" {attrs}/>' for x in [10, 58])
        add("twice-" + label, two, both)
        definition = f'<defs><image id="i" {attrs}/></defs>'
        add("use-" + label, definition + '<use href="#i" x="10" y="14"/><use href="#i" x="58" y="14"/>', both)
        nested = data_url("image/svg+xml", (FRAME + two + "</svg>").encode())
        add("nested-" + label, f'<image width="100" height="60" href="{nested}"/>', both)
        add("hidden-" + label, f'<g display="none">{two}</g>', clear(10) + clear(58))

        image = f'<feImage x="10" y="14" {attrs}/>'
        add("filter-" + label, filtered(image), tile(10) + clear(58))
        flood = '<feFlood x="58" y="14" width="32" height="32" flood-color="blue"/>'
        checks = clear(10) + [check("Blue right tile", [60, 16, 28, 28], "#0000ff")]
        add("unused-" + label, filtered(image + flood), checks)

    (directory / "regions.json").write_text(json.dumps(cases, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="output directory for the SVGs and manifest")
    generate(parser.parse_args().directory)
