# When two renderers lose the same seven labels

The [Mermaid 11.17.2 export](../../Fixtures/diagrams/mermaid-11.17.2.svg)
contains a decision, two possible results and three named connections.
The exporter used XHTML inside `foreignObject` for the words. At 2×
SwiftDraw 0.31.0 and resvg scored **zero difference** under the normal
comparison threshold. A reader could see where the arrows went but
couldn't tell which branch meant yes.

| SwiftDraw 0.31.0 | [SwiftDraw fork at 987b005](https://github.com/bbdev-codex/SwiftDraw/tree/987b005) |
| --- | --- |
| ![Four empty boxes, three arrows and no words](upstream-2x.png) | ![Read leads to Valid? with Yes leading to Store and No leading to Retry](fork-2x.png) |
| **resvg 0.51.0** | **WebKit 22625.2.8.11.9** |
| ![The same missing labels in resvg](resvg-2x.png) | ![All four nodes and three connections have labels in WebKit](webkit-2x.png) |

These are the unmodified PNGs on macOS 27.2.1, with font smoothing off.
The same [source graph](../../generate-diagrams.py) also went through
[10.9.5](../../Fixtures/diagrams/mermaid-10.9.5.svg) and
[12.4.1](../../Fixtures/diagrams/mermaid-12.4.1.svg).
See the [exporter notice](../../Notices/Mermaid-MIT.txt).

## Check meaning as well as pixel differences

At each scale we checked every label, each arrowhead and the first box's
fill in all three diagrams. The version 12 export also has a shadow
check. The [measurements](readings.tsv) give the percentage of each
label and arrow region covered by the target color and the PNG digest
for all 54 renders. Coverage detects missing ink. Check the actual
words and arrow directions in the images too.

| Renderer | Labels | Arrowheads | Fills and shadows |
| --- | ---: | ---: | ---: |
| SwiftDraw 0.31.0 | 0/63 | 27/27 | 12/12 |
| Fork CLI | 63/63 | 27/27 | 12/12 |
| Fork direct draw | 63/63 | 27/27 | 12/12 |
| Fork PDF replay | 63/63 | 27/27 | 12/12 |
| WebKit | 63/63 | 27/27 | 12/12 |
| resvg | 0/63 | 27/27 | 12/12 |

The table below gives the percentage of ink pixels that differed from
WebKit before and after the change. The tools blur by one SVG unit and
flag a channel difference greater than 32. A zero still allows differences
below the threshold.

| Export | 1× | 2× | 3× |
| --- | ---: | ---: | ---: |
| 10.9.5 | 16.19 → 0.00 | 15.49 → 0.00 | 15.34 → 0.00 |
| 11.17.2 | 8.55 → 0.00 | 8.06 → 0.00 | 7.93 → 0.00 |
| 12.4.1 | 17.48 → 0.00 | 24.59 → 7.34 | 25.26 → 7.76 |

## Locate the remaining differences

In 12.4.1 the four nodes have two-unit strokes and a faint drop shadow.
At pixel column 114 in the 2× image, the top of Read spans four solid
rows in the fork and resvg. WebKit spreads the edge across seven rows.
All 4,108 red pixels below are within 0.881 SVG units of the authored
stroke centerlines. At 3× the maximum distance is 0.887. Both fit
inside half the stroke width.

![The WebKit differences trace the node outlines](mermaid12-webkit-diff-2x.png)

The [1× direct draw](mermaid12-direct-1x.png) and
[1× PDF replay](mermaid12-pdf-1x.png) of that export differ by 1.51%
on [white](mermaid12-diff-white-1x.png) and 0.81% on
[black](mermaid12-diff-black-1x.png). The 222 and 324 flagged pixels
lie along the three rectangles. The PDF places the end boxes within
0.002 SVG units of their authored coordinates. Replaying a 718 × 234
filtered image over about 179.45 × 58.5 pixels interpolates its edges.
Keep the fractional positions for zoom. At 2× and 3× no pixels crossed
the comparison threshold on either background.

## Reproduce

From the repository root, use the [corpus build steps](../../README.md)
and the same rendering revision for the CLI and PDF tool. Run this
small subset with resvg on the path. The last PDF check at 1× returns
status 1 for the known difference. Inspect its report and both maps.

```sh
out=$(mktemp -d .build/mermaid.XXXXXXXX)
mkdir -p "$out/input/diagrams"
cp Tools/Corpus/Fixtures/diagrams/mermaid-*.svg "$out/input/diagrams/"
python3 -B - <<'PY' > "$out/regions.json"
import json
from pathlib import Path
regions = json.loads(Path("Tools/Corpus/regions.json").read_text())
print(json.dumps({k: v for k, v in regions.items() if k.startswith("diagrams/mermaid-")}))
PY
pdf_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-pdf-diff
for scale in 3 2 1; do
  dir="$out/${scale}x"
  "$diff_tool" compare --base 0.31.0 --swiftdraw-path "$cli" --jobs 1 --resvg \
    --scale "$scale" --out "$dir" "$out/input"
  "$diff_tool" check "$out/regions.json" "$dir"
  "$pdf_tool" --regions "$out/regions.json" --scale "$scale" --out "$dir-pdf" "$out/input"
done
```

With ImageMagick 7 and Python 3, measure the distance from each red
pixel center to the nearest authored outline. Use the original difference
maps for this export. The script checks their dimensions and color key.

```sh
python3 -B Tools/Corpus/Review/Mermaid/outlines.py \
  "$out"/1x-pdf/diff-*/diagrams/mermaid-12.4.1.png \
  "$out"/[23]x/diff/diagrams/mermaid-12.4.1.webkit.png
```
