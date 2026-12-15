#!/usr/bin/env python3
"""Compare matching panels or labels within a sample. Needs Python 3 and ImageMagick 7."""
import argparse
from pathlib import Path
import struct
import subprocess


def load(path, width, height):
    with path.open("rb") as file:
        w, h = struct.unpack(">II", file.read(24)[16:])
    scale = w // width
    if scale not in (1, 2, 3) or (w, h) != (width * scale, height * scale):
        raise ValueError(f"Unexpected size for {path}")
    raw = subprocess.check_output(["magick", path.resolve(), "-colorspace", "sRGB", "-depth", "8", "RGBA:-"])
    if len(raw) != w * h * 4:
        raise ValueError(f"Expected one PNG at {path}")
    return scale, raw


def rules(path):
    s, raw = load(path, 264, 96)

    def panel(x):
        for y in range(8 * s, 88 * s):
            index = (y * 264 + x) * s * 4
            yield raw[index:index + 72 * s * 4]

    # A filter region, a primitive subregion and ordinary rectangles.
    a, b, control = [b"".join(panel(x)) for x in (8, 96, 184)]
    differences = [sum(p[i:i + 4] != control[i:i + 4] for i in range(0, len(p), 4)) for p in (a, b)]

    # All three being blank or all snapping to the pixel grid must also fail.
    # Check each side of each centreline away from the crossing and the caps.
    def channel(x, y, component):
        return control[(y * 72 * s + x) * 4 + component]

    yellow = [channel(x, 16 * s, 0) for x in (36 * s - 1, 36 * s)]
    teal = [channel(20 * s, y, 1) for y in (40 * s - 1, 40 * s)]
    red = 24 + (246 - 24) * 0.175 * s
    green = 44 + (233 - 44) * min(1, 0.35 * s)
    ok = all(abs(v - red) <= 2 for v in yellow) and all(abs(v - green) <= 2 for v in teal)
    print(f"{path}  differing pixels {differences}  control red {yellow}  control green {teal}")
    return differences == [0, 0] and ok


def labels(path):
    s, raw = load(path, 338, 122)

    def mask(x, y, width, height, include):
        pixels = set()
        for j in range(height * s):
            offset = ((j + y * s) * 338 + x) * s * 4
            for i in range(width * s):
                p = offset + 4 * i
                if raw[p + 3] == 255 and include(*raw[p:p + 3]):
                    pixels.add((i, j))
        return pixels

    def ink(r, g, b):
        return r < 130

    # Compare silhouettes of each A and B after registration. The dark blue
    # and teal letters have slightly different contrast at antialiased edges.
    overlap = []
    for x in (69, 115, 241, 287):
        top, bottom = [mask(x, y, 32, 32, ink) for y in (19, 72)]
        overlap.append(len(top & bottom) / max(1, len(top | bottom)) if len(top) >= 100 * s**2 else 0)

    # These two controls assume the Mac font set, including Apple Color Emoji.
    accents = [len(mask(18, y, 20, 6, ink)) / s**2 for y in (23, 76)]

    def gold(r, g, b):
        return r > 188 and g > 102 and b < 125

    faces = [len(mask(181, y, 42, 44, gold)) / s**2 for y in (12, 65)]
    print(f"{path}  letter overlap {[round(x, 3) for x in overlap]}  "
          f"accent areas {[round(x, 1) for x in accents]}  gold areas {[round(x, 1) for x in faces]}")
    return min(overlap) >= 0.85 and min(accents) >= 6 and faces[0] >= 250 and faces[1] >= 100


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", nargs="+", type=Path, help="Folders containing both rendered PNGs")
    checks = []
    for folder in parser.parse_args().folders:
        checks.append(rules(folder / "filter-flood-hairlines.png"))
        checks.append(labels(folder / "text-scalar-positions.png"))
    raise SystemExit(0 if all(checks) else 1)
