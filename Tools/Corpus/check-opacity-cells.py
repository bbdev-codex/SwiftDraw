#!/usr/bin/env python3
"""Check alpha across every row of opacity-cells.svg with Python 3 and ImageMagick 7."""
import argparse
from collections import Counter
from pathlib import Path
import struct
import subprocess


def check(path):
    with path.open("rb") as image:
        width, height = struct.unpack(">II", image.read(24)[16:24])
    scale = width // 72
    if scale not in (1, 2, 3) or (width, height) != (72 * scale, 24 * scale):
        raise ValueError(f"Unexpected size for {path}")
    raw = subprocess.check_output(["magick", path.resolve(), "-depth", "8", "RGBA:-"])
    if len(raw) != width * height * 4:
        raise ValueError(f"Expected one RGBA image for {path}")

    # Two 50% fills each cover half the boundary pixel at odd scales.
    # Source-over combines 25% and 25% to give 43.75% opacity there.
    alpha = raw[3::4]
    seam = 23 * scale // 2
    panel = 24 * scale
    expected = [128] * panel
    if scale % 2:
        expected[seam] = 112
    target = bytes(expected * 2 + [128] * panel)
    rows = [alpha[i:i + width] for i in range(0, len(alpha), width)]
    errors = sum(a != b for row in rows for a, b in zip(row, target))
    paired = sum(a != b for row in rows for a, b in zip(row[:panel], row[panel:2 * panel]))
    overlap = {v for row in rows for v in row[56 * scale:64 * scale]}
    seams = [sorted({row[seam + offset] for row in rows}) for offset in (0, panel)]
    print(f"{path}  alpha counts {dict(Counter(alpha))}  seams {seams}  "
          f"overlap {sorted(overlap)}  unequal pairs {paired}  unexpected pixels {errors}")
    return errors == 0 and paired == 0 and overlap == {128}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("png", type=Path, nargs="+")
    results = [check(path) for path in parser.parse_args().png]
    raise SystemExit(0 if all(results) else 1)
