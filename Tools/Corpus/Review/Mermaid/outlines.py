"""Locate red pixels in the Mermaid 12.4.1 difference maps. Requires ImageMagick 7."""
import argparse
from collections import Counter
from math import hypot
from pathlib import Path
from struct import unpack
import subprocess


def rectangle(x, y):
    return [(x, y), (x + 152, y), (x + 152, y + 45), (x, y + 45)]


# Apply the node translations and subtract the viewBox origin (4, 4).
OUTLINES = {
    "Read": rectangle(8, 71),
    "Store": rectangle(544.203125, 28.5),
    "Retry": rectangle(544.203125, 113.5),
    "Valid?": [(356.359375, 179), (441.859375, 93.5), (356.359375, 8), (270.859375, 93.5)],
}


def distance(x, y, a, b):
    """Distance to the line segment, including its two ends."""
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = ((x - a[0]) * dx + (y - a[1]) * dy) / (dx * dx + dy * dy)
    t = min(1, max(0, t))
    return hypot(x - a[0] - dx * t, y - a[1] - dy * t)


def inspect(path):
    with path.open("rb") as file:
        header = file.read(24)
    if len(header) != 24 or not header.startswith(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR"):
        raise ValueError(f"Expected a PNG difference map at {path}")
    w, h = unpack(">II", header[16:])
    if (w, h) not in [(704 * s, 187 * s) for s in (1, 2, 3)]:
        raise ValueError(f"Unexpected Mermaid 12 dimensions {w} × {h}")
    rgb = subprocess.check_output(["magick", path.resolve(), "-depth", "8", "rgb:-"])
    if len(rgb) != w * h * 3:
        raise ValueError("Expected a single RGB image")
    counts = Counter()
    farthest = 0
    segments = [(name, a, b) for name, points in OUTLINES.items() for a, b in zip(points, points[1:] + points[:1])]
    for i, (r, g, b) in enumerate(zip(rgb[::3], rgb[1::3], rgb[2::3])):
        if r == g == b:
            continue
        if (r, g, b) != (230, 30, 30):
            raise ValueError(f"Unexpected color in {path}. Supply the original difference map")
        x = (i % w + 0.5) * 704.203125 / w
        y = (i // w + 0.5) * 187 / h
        delta, shape = min((distance(x, y, a, b), name) for name, a, b in segments)
        counts[shape] += 1
        farthest = max(farthest, delta)
    return counts, farthest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("maps", type=Path, nargs="+")
    args = parser.parse_args()
    for path in args.maps:
        counts, maximum = inspect(path)
        print(f"{path}  {sum(counts.values())} pixels  {dict(counts)}  maximum {maximum:.6f} SVG units")
