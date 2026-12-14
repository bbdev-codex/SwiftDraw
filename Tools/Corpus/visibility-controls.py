#!/usr/bin/env python3
"""Generate additional text visibility and filter image controls for RESULTS.md."""
import argparse
import json
from pathlib import Path


FRAME = (
    '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
    'width="100" height="60" font-family="Courier, monospace" font-size="24" fill="red">'
)
BLUE = '<rect x="30" y="10" width="40" height="40" fill="blue"/>'
CSS = '<style>.show { visibility: visible; fill: blue }</style>'


def clear(x, width):
    rect = [x, 13, width, 30]
    return [
        {
            "label": f"Clear from x={x} over {matte}", "rect": rect, "matte": matte,
            "color": color, "tolerance": 1, "coverage": [100, 100],
        }
        for matte, color in [("white", "#ffffff"), ("black", "#000000")]
    ]


def visible_word():
    checks = clear(9, 28)
    for letter, x in [("O", 39), ("K", 54)]:
        checks.append({
            "label": f"Blue {letter} follows the hidden prefix", "rect": [x, 17, 14, 23],
            "color": "#0000ff", "tolerance": 35, "coverage": [8, 60],
        })
    return checks + clear(69, 29)


def labels():
    word = 'XX<tspan class="show">OK</tspan>XX'
    path = '<defs><path id="line" d="M10 37H100"/></defs>'
    hidden = '<text x="10" y="37" visibility="hidden">'
    lost = '<tref class="show" href="#missing"/>'
    return {
        "css": (hidden + word + '</text>', True),
        "nested": (
            '<g visibility="collapse"><text x="10" y="37"><tspan>' + word + '</tspan></text></g>',
            True,
        ),
        "path": (
            path + '<text visibility="hidden"><textPath href="#line">' + word + '</textPath></text>',
            True,
        ),
        "clip": (
            '<clipPath id="c" visibility="hidden"><text x="10" y="37" '
            'font-family="Courier, monospace" font-size="24">' + word + '</text></clipPath>'
            '<rect width="100" height="60" fill="blue" clip-path="url(#c)"/>',
            True,
        ),
        "plain": ('<text x="38.8" y="37" fill="blue">OK</text>', True),
        "inherited": (hidden + 'XX<tspan>OK</tspan>XX</text>', False),
        "display-none": ('<text display="none">' + word + lost + '</text>', False),
        "zero-opacity": (hidden + '<tspan opacity="0">' + word + lost + '</tspan></text>', False),
        "lost-text": (hidden + lost + '</text>', False),
        "lost-path": (hidden + '<textPath>' + word + '</textPath></text>', False),
    }


def filter_images():
    unused = '<feImage href="photo.png" result="unused"/>'
    return {
        "local": ('<feImage href="#blue"/>', True),
        "blank": ('<feImage href=""/>', False),
        "external": ('<feImage xlink:href="photo.png"/>', False),
        "unresolved": ('<feImage href="#absent"/>', False),
        "nongraphic": ('<feImage href="#gradient"/>', False),
        "invalid-shape": ('<feImage href="#invalid"/>', False),
        "malformed": ('<feImage href="data:image/svg+xml;base64,%%%"/>', False),
        "cycle": ('<feImage href="#self"/>', False),
        "offscreen": ('<feImage href="photo.png" x="150" width="10"/>', False),
        "zero-width": ('<feImage href="photo.png" width="0"/>', False),
        "unused": (unused + '<feImage href="#blue"/>', True),
    }


def generate(directory):
    directory.mkdir(parents=True)
    images = directory / "svg"
    images.mkdir()
    regions = {}

    def save(name, body, checks):
        svg = FRAME + body + "</svg>\n"
        (images / f"{name}.svg").write_bytes(svg.encode())
        regions[name] = {"size": [100, 60], "checks": checks}

    for name, (label, visible) in labels().items():
        save("visibility-" + name, CSS + label, visible_word() if visible else clear(5, 90))

    for name, (steps, painted) in filter_images().items():
        body = (
            f'<defs><g id="blue">{BLUE}</g><linearGradient id="gradient"/>'
            '<rect id="invalid" fill="blue"/>'
            '<filter id="filter" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="60">'
            f'{steps}</filter></defs>'
            '<rect id="self" width="100" height="60" filter="url(#filter)"/>'
        )
        checks = clear(5, 90)
        if painted:
            blue = {"label": "Blue center", "rect": [40, 20, 20, 20], "color": "#0000ff",
                    "tolerance": 1, "coverage": [100, 100]}
            checks = clear(5, 20) + [blue] + clear(75, 20)
        save("filter-image-" + name, body, checks)

    (directory / "regions.json").write_text(json.dumps(regions, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new folder for the SVGs and region manifest")
    generate(parser.parse_args().directory)
