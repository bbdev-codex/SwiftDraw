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


def flex_items(path):
    s, raw = load(path, 224, 76)
    # Compare the full flex column with its fixed twin, including background,
    # antialiasing and clipping. The PDF path may round a few channels by one.
    half = 112 * s * 4
    differences = 0
    maximum = 0
    for row in range(0, len(raw), 2 * half):
        for a, b in zip(raw[row:row + half], raw[row + half:row + 2 * half]):
            if a != b:
                differences += 1
                maximum = max(maximum, abs(a - b))

    # An engine that omits all foreign objects also produces identical panels.
    # Require the two backgrounds and the three pieces of text independently.
    def area(x, y, width, height, color, tolerance):
        target = bytes.fromhex(color + "ff")
        count = 0
        for j in range(y * s, (y + height) * s):
            start = (j * 224 + x) * s * 4
            for p in range(start, start + width * s * 4, 4):
                if all(abs(a - b) <= tolerance for a, b in zip(raw[p:p + 4], target)):
                    count += 1
        return count / s**2

    gateway = area(12, 14, 88, 24, "103e54", 34)
    port = area(24, 38, 38, 24, "663312", 34)
    number = area(62, 38, 26, 24, "663312", 34)
    top = area(12, 14, 88, 24, "d8efec", 2)
    bottom = area(24, 38, 64, 24, "fae5ca", 2)
    print(f"{path}  {differences} channel differences, max {maximum}  "
          f"Gateway {gateway:.1f}  Port {port:.1f}  80 {number:.1f}  fills {top:.1f} / {bottom:.1f}")
    return (maximum <= 1 and differences <= 12 * s**2 and gateway >= 60 and port >= 24
            and number >= 18 and top >= 1600 and bottom >= 1100)


def paired_labels(path, width, height, shift, checks):
    # The fixed right-hand panel uses independent user-space edges and positions.
    # Check visible ink in *both* panels. Two empty or identically wrong panels fail.
    s, raw = load(path, width, height)

    def sample(side, rect, inside):
        x, y, w, h = rect
        dx, dy = side
        hits = set()
        for row in range(y * s, (y + h) * s):
            start = ((row + dy * s) * width * s + (x + dx) * s) * 4
            for i in range(w * s):
                p = start + i * 4
                if raw[p + 3] >= 128 and inside(*raw[p:p + 3]):
                    hits.add((i, row))
        return hits

    failures = []
    areas = []
    overlap = 1
    for name, rect, ink, minimum in checks:
        actual, fixed = (sample(side, rect, ink) for side in ((0, 0), shift))
        a, b = len(actual) / s**2, len(fixed) / s**2
        areas.append(f"{name} {a:.1f}/{b:.1f}")
        if minimum == 0:
            if actual or fixed:
                failures.append(name)
        else:
            match = len(actual & fixed) / max(1, len(actual | fixed))
            overlap = min(overlap, match)
            if match < .97 or min(a, b) < minimum:
                failures.append(name)
    print(f"{path}  minimum overlap {overlap:.3f}  " + "  ".join(areas))
    if failures:
        print("Failed regions: " + ", ".join(failures))
    return not failures


def path_bounds(path):
    # The clip and mask leave complementary pairs of letters. The abrupt
    # colour change on the curve belongs between the two styled runs.
    def blue(r, g, b):
        return b > r + 50

    def orange(r, g, b):
        return r > b + 80

    def visible(r, g, b):
        return min(r, g, b) < 130

    checks = [
        ("clip T", (0, 0, 64, 52), blue, 100),
        ("clip I", (64, 0, 26, 52), blue, 100),
        ("clipped DE", (90, 0, 90, 52), visible, 0),
        ("masked TI", (0, 52, 90, 52), visible, 0),
        ("mask D", (90, 52, 26, 52), orange, 100),
        ("mask E", (116, 52, 64, 52), orange, 100),
        ("bend T", (0, 104, 60, 80), blue, 100),
        ("bend I", (60, 104, 30, 80), blue, 100),
        ("bend D", (90, 104, 30, 80), orange, 100),
        ("bend E", (120, 104, 60, 80), orange, 100),
        ("orange on TI", (0, 104, 90, 80), orange, 0),
        ("blue on DE", (90, 104, 90, 80), blue, 0),
    ]
    return paired_labels(path, 380, 184, (200, 0), checks)


def flex_rtl(path):
    def white(r, g, b):
        return min(r, g, b) >= 248

    def dark(r, g, b):
        return max(r, g, b) < 90

    def teal(r, g, b):
        return r < 50 and 90 < g < 110 and 105 < b < 130

    def gold(r, g, b):
        return r > 220 and 160 < g < 190 and b < 85

    checks = []
    for name, rect, ink, background in [
        ("row A", (96, 5, 44, 20), white, teal),
        ("row B", (72, 5, 24, 20), dark, gold),
        ("column A", (96, 30, 44, 20), white, teal),
        ("column B", (116, 50, 24, 20), dark, gold),
    ]:
        checks.append((name, rect, ink, 6))
        checks.append((name + " fill", rect, background, rect[2] * rect[3] * .8))
    return paired_labels(path, 292, 80, (144, 0), checks)


def script_metrics(path):
    def dark(r, g, b):
        return r < 82 and g < 95 and 55 < b < 135

    def green(r, g, b):
        return r < 100 and g > r + 45 and g > b + 10

    def red(r, g, b):
        return r > g + 70 and r > b + 60

    checks = [
        ("base X", (14, 42, 44, 49), dark, 120),
        ("upper N", (58, 42, 21, 49), green, 35),
        ("nested exponent", (79, 42, 19, 49), green, 18),
        ("new face m", (98, 42, 38, 49), green, 20),
        ("base H", (14, 111, 44, 43), dark, 120),
        ("lower digit", (58, 116, 22, 49), red, 25),
        ("base O", (81, 111, 44, 43), dark, 120),
    ]
    return paired_labels(path, 340, 178, (170, 0), checks)


def nested_lengths(path):
    def navy(r, g, b):
        return r < 100 and g < 105 and b > r + 15

    def green(r, g, b):
        return r < 100 and g > r + 55 and g > b + 6

    checks = [
        ("spaced left A", (0, 6, 44, 32), navy, 40),
        ("spaced B", (44, 6, 56, 32), green, 40),
        ("spaced C", (100, 6, 56, 32), green, 40),
        ("spaced right A", (156, 6, 44, 32), navy, 40),
    ]
    for i, label in enumerate(("first A", "second A", "B", "C", "third A", "fourth A")):
        checks.append(("scaled " + label, (16 + i * 28, 82, 28, 32), green if i in (2, 3) else navy, 70))
    return paired_labels(path, 200, 156, (0, 32), checks)


def station(path):
    s, raw = load(path, 380, 200)

    def band(top, bottom):
        # The guide has red 175 and the paper 245. Ignore the rounded corners.
        count, left, right = 0, 380 * s, 0
        for y in range(top * s, bottom * s):
            for x in range(6 * s, 374 * s):
                i = 4 * (y * 380 * s + x)
                if raw[i] < 168 and raw[i + 3] == 255:
                    count += 1
                    left = min(left, x)
                    right = max(right, x + 1)
        return count / s**2, left / s, right / s

    north, _, _ = band(6, 90)
    middle, left, right = band(90, 114)
    south, _, _ = band(114, 194)
    # One space in the 20-unit Helvetica parent belongs to the middle chunk.
    center = (left + right) / 2
    expected = 190 - 0.5 * 20 * 569 / 2048
    print(f"{path}  areas {north:.1f}, {middle:.1f}, {south:.1f}  "
          f"station width {right - left:.2f}  center {center:.2f}")
    return (600 <= north <= 1100 and 600 <= south <= 1100 and 210 <= middle <= 390
            and 87 <= right - left <= 95 and abs(center - expected) <= 0.9)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folders", nargs="+", type=Path, help="Folders containing the rendered PNGs")
    parser.add_argument("--flex-items", action="store_true", help="Also check the two Gateway cards")
    parser.add_argument("--label-bounds", action="store_true", help="Also check text paths and RTL flex boxes")
    parser.add_argument("--fitted-text", action="store_true", help="Also check script baselines and nested lengths")
    parser.add_argument("--path-spacing", action="store_true", help="Also check Central Station and both curved labels")
    args = parser.parse_args()
    checks = []
    for folder in args.folders:
        checks.append(rules(folder / "filter-flood-hairlines.png"))
        checks.append(labels(folder / "text-scalar-positions.png"))
        if args.flex_items:
            checks.append(flex_items(folder / "foreign-object-flex-items.png"))
        if args.label_bounds:
            checks.append(path_bounds(folder / "textpath-bounds.png"))
            checks.append(flex_rtl(folder / "foreign-object-flex-rtl.png"))
        if args.fitted_text:
            checks.append(script_metrics(folder / "text-script-metrics.png"))
            checks.append(nested_lengths(folder / "text-length-nested-spans.png"))
        if args.path_spacing:
            checks.append(station(folder / "textpath-mixed.png"))
    raise SystemExit(0 if all(checks) else 1)
