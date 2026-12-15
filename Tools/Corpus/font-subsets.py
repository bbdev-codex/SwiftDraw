#!/usr/bin/env python3
# SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
"""Generate font-subsets.svg, its regions and two original test fonts with fontTools 4.56.0."""
import argparse
import base64
from io import BytesIO
import json
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen


def subset(letter, width, height, advance):
    """Both fonts use GID 1 and the same names. Only the mappings, metrics and outlines differ."""
    font = FontBuilder(1000, isTTF=True)
    # The TrueType header requires two dates. Keep them constant across runs.
    font.font.recalcTimestamp = False
    font.font["head"].created = font.font["head"].modified = 3800000000
    font.setupGlyphOrder([".notdef", letter])
    font.setupCharacterMap({ord(letter): letter})
    pen = TTGlyphPen(None)
    pen.moveTo((100, 0))
    pen.lineTo((100, height))
    pen.lineTo((100 + width, height))
    pen.lineTo((100 + width, 0))
    pen.closePath()
    font.setupGlyf({".notdef": TTGlyphPen(None).glyph(), letter: pen.glyph()})
    font.setupHorizontalMetrics({".notdef": (500, 0), letter: (advance, 100)})
    font.setupHorizontalHeader(ascent=800, descent=-200)
    font.setupNameTable(dict(familyName="SwiftDraw Split", styleName="Regular",
                             fullName="SwiftDraw Split Regular", psName="SwiftDrawSplit-Regular"))
    font.setupOS2(sTypoAscender=800, sTypoDescender=-200, usWinAscent=800, usWinDescent=200)
    font.setupPost(keepGlyphNames=False)
    output = BytesIO()
    font.save(output)
    return output.getvalue()


# At size 40, A advances 16 and B advances 32. Both leave four units on each side.
# Specify the expected rectangles independently, as (left, width) in the text panel.
ROWS = [
    ("Path", "#81dbca", 42, '<text><textPath xlink:href="#level">ABBA</textPath></text>',
     [(28, 8), (44, 24), (76, 24), (108, 8)]),
    ("Spaced", "#ffcd67", 86, '<text x="12" y="86" font-family="OtherLetters, Split" letter-spacing="8">BAAB</text>',
     [(16, 24), (56, 8), (80, 8), (104, 24)]),
    ("Fitted", "#ffa07b", 130, '<text x="24" y="130" textLength="96" lengthAdjust="spacingAndGlyphs">AABBAA</text>',
     [(27, 6), (39, 6), (51, 18), (75, 18), (99, 6), (111, 6)]),
]


def generate(directory):
    lines = [
        '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"',
        '     width="288" height="144" viewBox="0 0 288 144" font-family="Split" font-size="40">',
        '  <!-- SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt. -->',
        '  <title>Two font subsets with the same PostScript name</title>',
        '  <desc>The columns should match. The left sets letters on a path, spaced apart and fitted to a width.',
        '    The right repeats their shapes with rectangles.</desc>',
        '  <style>',
    ]
    for letter, width, height, advance in (("A", 200, 700, 400), ("B", 600, 200, 800)):
        data = subset(letter, width, height, advance)
        (directory / f"Split{letter}.ttf").write_bytes(data)
        encoded = base64.b64encode(data).decode("ascii")
        lines.append(f"    @font-face {{font-family: Split; unicode-range: U+{ord(letter):04X}; "
                     f"src: url(data:font/ttf;base64,{encoded}) format('truetype')}}")
    lines.extend([
        "    @font-face {font-family: OtherLetters; unicode-range: U+0043-005A; src: local('Courier')}",
        '  </style>',
        '  <defs><path id="level" d="M24 42H128"/></defs>',
        '  <rect width="288" height="144" fill="#142d38"/>',
        '  <path d="M144 12V132" fill="none" stroke="#44616b" stroke-width="2"/>',
        '  <!-- A is tall and B is wide. OtherLetters excludes both, even when Courier is installed. -->',
    ])
    checks = []

    def check(label, rect, color):
        checks.append(dict(label=label, rect=rect, color=color, tolerance=2, coverage=[100, 100]))

    for name, color, baseline, text, marks in ROWS:
        lines.extend([f'  <g fill="{color}">', "    " + text])
        for index, (x, width) in enumerate(marks, 1):
            height = 28 if width <= 8 else 8
            y = baseline - height
            lines.append(f'    <rect x="{x + 144}" y="{y}" width="{width}" height="{height}"/>')
            for kind, offset in (("text", 0), ("control", 144)):
                check(f"{name} {kind} {index}", [x + offset + 1, y + 1, width - 2, height - 2], color)
        # A substituted for B adds ink above B. A substituted by B leaks to its right.
        a, stem = next(mark for mark in marks if mark[1] <= 8)
        b = next(x for x, width in marks if width > 8)
        check(f"{name} gap after A", [a + stem + 1, baseline - 7, stem - 2, 6], "#142d38")
        check(f"{name} space above B", [b + 1, baseline - 25, stem - 2, 14], "#142d38")
        lines.append("  </g>")
    lines.append("</svg>")
    (directory / "font-subsets.svg").write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    records = ",\n".join("      " + json.dumps(item) for item in checks)
    manifest = '{\n  "font-subsets": {\n    "size": [288, 144],\n    "checks": [\n' + records + '\n    ]\n  }\n}\n'
    (directory / "font-subsets-regions.json").write_bytes(manifest.encode("utf-8"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new output directory")
    args = parser.parse_args()
    try:
        args.directory.mkdir(parents=True)
    except FileExistsError:
        parser.error(f"Output already exists: {args.directory}")
    generate(args.directory)
