#!/usr/bin/env python3
"""Check both rows of a rendered Samples.bundle/crisp-geometry.svg using ImageMagick 7."""
import argparse
import math
from pathlib import Path
import struct
import subprocess


def check(path):
    with path.open("rb") as source:
        width, height = struct.unpack(">II", source.read(24)[16:24])
    scale = width // 120
    if scale not in (1, 2, 3) or (width, height) != (120 * scale, 48 * scale):
        raise ValueError(f"Unexpected size for {path}")
    rgba = subprocess.check_output([
        "magick", path.resolve(), "-colorspace", "sRGB", "-depth", "8", "RGBA:-"
    ])
    if len(rgba) != width * height * 4 or set(rgba[3::4]) != {255}:
        raise ValueError(f"Expected one opaque PNG at {path}")
    pixels = [rgba[i:i + 3] for i in range(0, len(rgba), 4)]
    middle = len(pixels) // 2
    differences = [i for i in range(middle) if pixels[i] != pixels[i + middle]]

    def box(x, y, size):
        return [pixels[j * width + i]
                for j in range(y * scale, (y + size) * scale)
                for i in range(x * scale, (x + size) * scale)]

    # The green channel spans 79 in the solid fill to 255 on white.
    def measure(x):
        ink = [255 - p[1] for p in box(x, 0, 24)]
        area = sum(ink) / (176 * scale**2)
        return area, sum(0 < v < 176 for v in ink)

    expected = [math.pi * 9.5**2, math.hypot(19, 15.1), 15.5**2, 108]
    shapes = [measure(x) for x in (0, 24, 48, 72)]
    smooth = all(partial and abs(area - target) <= max(1, 0.02 * target)
                 for (area, partial), target in zip(shapes, expected))

    # Follow the stroke at a quarter of full coverage, including diagonal neighbors.
    ink = {(i, j) for j in range(24 * scale) for i in range(24 * scale, 48 * scale)
           if 255 - pixels[j * width + i][1] >= 44}
    components = 0
    while ink:
        components += 1
        stack = [ink.pop()]
        while stack:
            x, y = stack.pop()
            for i in range(x - 1, x + 2):
                for j in range(y - 1, y + 2):
                    if (i, j) in ink:
                        ink.remove((i, j))
                        stack.append((i, j))

    solid = [(11, 11), (59, 11), (83, 15)]
    centers = all(set(box(x, y, 2)) == {b"\x19\x4f\x68"} for x, y in solid)
    white = all(set(box(x, y, 2)) == {b"\xff\xff\xff"} for x, y in [(1, 1), (83, 4)])
    tiles = {p for x in (100, 108, 114) for p in box(x, 10, 2)}
    translucent = len(tiles) == 1 and all(
        abs(v - target) <= 1 for v, target in zip(tiles.pop(), (140, 167, 180))
    )
    interiors = centers and white and translucent
    marks = "  ".join(f"{name} {area:.3f} ({partial} partial)" for name, (area, partial)
                      in zip(["circle", "slope", "square", "arch"], shapes))
    print(f"{path}  differing pixels {len(differences)}  {marks}  "
          f"stroke components {components}  interiors {interiors}")
    if differences:
        parts = ["circle", "slope", "square", "arch", "tiles"]
        affected = sorted({parts[(i % width) // (24 * scale)] for i in differences})
        largest = max(abs(a - b) for i in differences
                      for a, b in zip(pixels[i], pixels[i + middle]))
        print(f"  Affected marks {', '.join(affected)}  maximum channel change {largest}")
    return not differences and smooth and components == 1 and interiors


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("png", type=Path, nargs="+")
    checks = [check(path) for path in parser.parse_args().png]
    raise SystemExit(0 if all(checks) else 1)
