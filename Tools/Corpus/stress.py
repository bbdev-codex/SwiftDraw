#!/usr/bin/env python3
"""Generate deterministic SVG workload and rejection cases, independently of the rendering suite."""
import argparse
from pathlib import Path
import struct
import subprocess
import tempfile


SIZE = 'xmlns="http://www.w3.org/2000/svg" width="960" height="540" viewBox="0 0 960 540"'
INK = ("#18365b", "#9b385e", "#e59b48", "#14756b")


def icons():
    yield '<defs><path id="star" d="M7 1L9 5L14 6L10 9L11 14L7 12L3 14L4 9L0 6L5 5Z"/></defs>'
    for row in range(36):
        for col in range(60):
            color = INK[(row + col) % 4]
            yield f'<use href="#star" x="{col * 16}" y="{row * 15}" fill="{color}"/>'


def markers():
    yield '<defs><marker id="point" markerWidth="4" markerHeight="4" refX="2" refY="2">'
    yield '<circle cx="2" cy="2" r="2" fill="#9b385e"/></marker></defs>'
    for channel in range(24):
        yield '<polyline stroke="#18365b" fill="none" marker-mid="url(#point)" points="'
        yield ' '.join(f'{6 + 9 * i},{6 + channel * 22 + (i * 7 + channel * 3) % 14}' for i in range(106))
        yield '"/>'


def waveform():
    # 120,000 segments. Integer coordinates keep the file identical on all platforms.
    for row in range(60):
        yield f'<path fill="none" stroke="{INK[row % 4]}" stroke-width=".65" d="M0 {9 * row + 4}'
        for i in range(1, 2001):
            x = i * 48
            yield f'L{x // 100}.{x % 100:02d} {9 * row + 1 + (i * 5 + row) % 7}'
        yield '"/>'


def heatmap():
    yield '<style>'
    for shade in range(96):
        yield f'.matrix g[data-kind="row"] > .s{shade} {{ fill: rgb({24 + shade},{60 + shade},{220 - shade}); }}'
    yield '</style><g class="matrix">'
    for row in range(54):
        yield f'<g data-kind="row" transform="translate(0 {row * 10})">'
        for col in range(96):
            shade = (row * 15 + col * 9) % 96
            yield f'<rect class="s{shade}" x="{col * 10}" width="9" height="9"/>'
        yield '</g>'
    yield '</g>'


def masks():
    yield '<defs><mask id="cut" maskContentUnits="objectBoundingBox">'
    yield '<rect width="1" height="1" fill="white"/><circle cx=".5" cy=".5" r=".25" fill="black"/>'
    yield '</mask></defs>'
    for i in range(72):
        x, y = (i % 12) * 80, (i // 12) * 90
        yield f'<rect x="{x}" y="{y}" width="76" height="84" fill="{INK[i % 4]}" opacity=".8" mask="url(#cut)"/>'


def gradients():
    yield '<defs><linearGradient id="g0"><stop offset="0" stop-color="#14756b"/>'
    yield '<stop offset="1" stop-color="#e59b48"/></linearGradient>'
    for i in range(1, 11):
        yield f'<linearGradient id="g{i}" href="#g{i - 1}" gradientTransform="rotate({i * 5} .5 .5)"/>'
    yield '</defs>'
    for i in range(60):
        x, y = (i % 10) * 96, (i // 10) * 90
        yield f'<rect x="{x}" y="{y}" width="90" height="84" fill="url(#g{1 + i % 10})"/>'


def dense_grid():
    for y in range(225):
        for x in range(480):
            yield f'<rect x="{2 * x}" y="{2 * y}" width="1" height="1"/>'


def long_metadata():
    yield '<metadata>'
    block = '0123456789abcdef' * 4096
    for _ in range(65 * 16):
        yield block
    yield '</metadata><circle cx="480" cy="270" r="50"/>'


def generate(directory):
    directory.mkdir(parents=True, exist_ok=False)
    valid = [icons, markers, waveform, heatmap, masks, gradients]
    large = [dense_grid, long_metadata]
    for group, cases in [('render', valid), ('over-limit', large)]:
        folder = directory / group
        folder.mkdir()
        for case in cases:
            with (folder / f"{case.__name__}.svg").open("w", encoding="utf-8", newline="\n") as output:
                output.write(f"<svg {SIZE}>\n")
                for fragment in case():
                    output.write(fragment + "\n")
                output.write("</svg>\n")
    malformed = directory / "malformed"
    malformed.mkdir()
    (malformed / "mismatched.svg").write_bytes(f"<svg {SIZE}><g></svg>".encode())
    (malformed / "truncated.svg").write_bytes(f'<svg {SIZE}><path d="M10'.encode())
    (malformed / "entity.svg").write_bytes(f"<svg {SIZE}><text>A & B</text></svg>".encode())


def expected_png(path):
    if not path.is_file():
        return False
    with path.open("rb") as png:
        header = png.read(24)
    return (len(header) == 24 and header.startswith(b"\x89PNG\r\n\x1a\n")
            and struct.unpack(">II", header[16:24]) == (960, 540))


def check(directory, cli):
    # Only run the supplied, locally built CLI. Never send excessive or malformed files to browser references.
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for svg in sorted(directory.glob("*/*.svg")):
            output = Path(tmp) / f"{svg.stem}.png"
            try:
                result = subprocess.run(
                    [cli, svg, "--format", "png", "--scale", "1x", "--output", output],
                    capture_output=True, timeout=30,
                )
            except subprocess.TimeoutExpired:
                print("Timed out", svg.name)
                failures += 1
                continue
            if svg.parent.name == "render":
                ok = result.returncode == 0 and expected_png(output)
            else:
                ok = result.returncode == 70 and not output.exists()
            print("PASS" if ok else "FAIL", svg.name, svg.stat().st_size, "bytes, exit", result.returncode)
            failures += int(not ok)
    if failures:
        raise SystemExit(f"{failures} unexpected results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new output directory")
    parser.add_argument("--check", type=Path, help="exercise the new cases with this local swiftdrawcli")
    args = parser.parse_args()
    generate(args.directory)
    if args.check:
        check(args.directory, args.check.resolve(strict=True))
