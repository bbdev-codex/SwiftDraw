# An arrow needs a shaft

An arrowhead and a ruler can survive a missing rectangle. The top left
arrow uses numbers. The other seven use CSS units for the shaft. Read the
[unit key and checks](../../LengthUnits/) from left to right.

| [Before, 4a7b390](https://github.com/bbdev-codex/SwiftDraw/tree/4a7b390) | [After, 1841cff](https://github.com/bbdev-codex/SwiftDraw/tree/1841cff) |
| --- | --- |
| ![Just one of the eight arrows has a shaft](before.png) | ![All eight arrows have a blue shaft and an orange tip](after.png) |
| **resvg 0.51.0** | **WebKit 22625.2.8.11.9** |
| ![The same seven shafts are missing](resvg.png) | ![WebKit draws all eight arrows](webkit.png) |

These are the original 2× PNGs from `swiftdraw-diff report` on macOS
27.2.1. The tool compares images over white. With its default blur and
channel threshold of 32 the old CLI scored **0% difference from resvg**.
Seven missing shafts account for all 14 failed checks. Every tip passed.
WebKit and the revised CLI agree at that threshold at all three scales.

| Arrow checks at each of 1×, 2× and 3× | CLI | Native drawing | PDF playback | WebKit | resvg |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before | 10/24 | 10/24 | 10/24 | 24/24 | 10/24 |
| After | 24/24 | 24/24 | 24/24 | 24/24 | 10/24 |

## A mixed verdict on nine bars

In [this drawing](../../../../Samples.bundle/document-lengths.svg) every
row must cover the same area. Each column has one numeric control, one
dash and one rectangle inside a scaled viewport. Each bar spans 48 × 16
units. The bars must cover 24% of the page and leave no red guides visible.

| Before | After |
| --- | --- |
| ![Two rows of exposed red guides](bars-before.png) | ![Three rows of equal blue bars](bars-after.png) |

At 2× the revised CLI reduced its difference from WebKit from 23.09% to
0%. Its difference from resvg increased from 0.93% to 22.95%. The three
numeric controls are the only bars for which resvg passed the
[area checks](../../document-regions.json). The CLI, native drawing, PDF
playback and WebKit each passed all 11 checks at all three scales.
The other 270 sample classifications were unchanged against `4a7b390`.
For reproduction use [the sample guide](../../README.md#running-all-sample-checks-together)
and [the ruler commands](../../LengthUnits/#measuring-svg-lengths-with-a-ruler).
For the earlier build, run the same input files and checks with the
earlier CLI and PDF tools.

## Paint servers and a nested mask

The [striped card](../../../../Samples.bundle/definition-lengths.svg)
uses a pair of colors at a hard stop in a gradient, repeated pairs in
a pattern tile and a mask in a nested viewport. Its first and last
rows split exactly in half. The middle row has seven pairs, each
16 units wide per color. [Eighteen rectangles](../../definition-regions.json)
require complete coverage through the last pixel. The viewport and the
inherited font are those of the definition, including any enclosing
groups. A later reference does not move the gradient or resize its tile.

| `1841cff` | `e744d8c` | WebKit | resvg |
| --- | --- | --- | --- |
| ![Solid middle and lower rows](definition-before.png) | ![Two splits and seven pairs](definition-after.png) | ![Expected grid](definition-webkit.png) | ![Solid orange middle row](definition-resvg.png) |

SwiftDraw's CLI and direct renderer went from 10 to 18 passes at each of
1×, 2× and 3×. WebKit passed all 18. resvg passed 11. At 2× the CLI's
difference from WebKit fell from 22.03% to zero while the difference
from resvg increased from 10.50% to 11.53%. The pattern is the reason
to prefer WebKit here. Its 32-unit period is one `em` at the `defs`
element, which has a font size of two times the root's 16 units.

In [the first PDF](definition-pdf-edge.png), `8112a85` had the right
geometry. The mask was still interpolated across the split. The
1× pixels in columns 127 and 128 had RGB values (57, 163, 131) and
(241, 157, 86). This left only 99.11% exact coverage on each side.
Even 3× replay failed with 99.70% on each side. The gray mask samples
in the PDF itself changed directly from 255 to 0. When a single filled
rectangle meets a rectangular clip on integral device pixels, using
their intersection for the mask image puts the split on the edge of that
image. [After this change](definition-pdf-fixed.png), the same columns
contain (22, 165, 140) and (245, 156, 85). The PDF passes all 18 checks
at every scale. General paths and fractional, rotated and skewed
intersections retain the larger sampling area.

## A number and a percentage behave differently

In [the five bars](../../../../Samples.bundle/line-height-units.svg),
the root sets a font size of 16 and a line height of 1.5. This makes
`1rlh` equal to 24 units. Both of the first two bars have a 12-unit
font size inside a group with a 24-unit font size.

- The first group sets `line-height: 2`. The rectangle inherits a factor
  of two, so its height is 2 × 12 = 24.
- The second group sets `line-height: 200%`. The group computes 48
  units and its children inherit that length.
- The middle bar has a local line height of 32 units and is three lines
  high. The last two bars use root units and numeric controls.

| Before | After | WebKit | resvg |
| --- | --- | --- | --- |
| ![Four red guides exposed](line-before.png) | ![Five bars in a symmetric chart](line-after.png) | ![Reference chart](line-webkit.png) | ![Last bar only](line-resvg.png) |

The [ten checks](../../line-height-regions.json) cover each rectangle,
the total area per color, exposed guides and the baseline. At 1×, 2× and
3×, the CLI, direct and PDF results increased from two passes to ten.
WebKit passed ten and resvg passed two. For a separate XHTML label,
both WebKit and native layout advanced 37 pixels and then 38 at a
37.5-pixel spacing. Check the individual positions and their sum to catch
rounding drift in either direction.

`line-height` is a [CSS property](https://www.w3.org/TR/css-inline-3/#line-height-property).
SVG 2 does not list it among the [presentation attributes](https://www.w3.org/TR/SVG2/styling.html#PresentationAttributes).
A standalone XML `line-height="50"` does not set it. With Core Text,
`normal` uses the first available face at its computed size. The
portable parser keeps a factor of 1.2 when measurements are unavailable.
The Apple renderer also uses this estimate outside its measurement
limits of 4,096 points, 64 families and 8,192 bytes of family names.

## The same shadow in two units

In [filter-lengths.svg](../../../../Samples.bundle/filter-lengths.svg)
the top row uses relative lengths. On the bottom row the author
specifies the same lengths directly in pixels. The left shadow moves
half the root font size to the right and half the root line height down.
The middle shadow moves 3.125% of the 256-unit viewport width to the
right and 75% of a 16-unit line down. Both offsets are (8, 12). The
blur on the right uses 1.25% of the 160-unit viewport height, or 2.

| Before, `5deb826` | After, `ffe8a22` |
| --- | --- |
| ![Shadows and blur missing from the first row](filter-before.png) | ![Two rows with matching shadows and blur](filter-after.png) |
| **WebKit 22625.2.8.11.9** | **resvg 0.51.0** |
| ![Six sharp squares with no shadows](filter-webkit.png) | ![Only the lower row has filters](filter-resvg.png) |

The sample comparison at a channel threshold of 32 reported a regression.
The new drawing moved from 5.60% to 11.19% different from WebKit and
from 0% to 5.60% different from resvg. WebKit missed even the numeric
shadows. The [28 checks](../../filter-length-regions.json) require the
sources, the exposed strips of shadow, clear margins and softened edges.
The [filter functions](https://www.w3.org/TR/filter-effects-1/#FilterFunctions)
accept [CSS lengths](https://www.w3.org/TR/css-values-4/#relative-lengths).
An independent image render confirms the result.

![Chrome 159 renders both rows identically](filter-chrome.png)

| Checks at 1×, 2×, 3× | Before | After resolving units, `8ab515d` | After keeping hard edges, `ffe8a22` |
| --- | ---: | ---: | ---: |
| CLI and direct drawing | 22, 22, 22 | 28, 28, 28 | 28, 28, 28 |
| PDF playback | 18, 22, 22 | 20, 28, 28 | 28, 28, 28 |
| WebKit | 16, 16, 16 | 16, 16, 16 | 16, 16, 16 |
| resvg | 22, 22, 22 | 22, 22, 22 | 22, 22, 22 |
| Chrome 159.0.8154.59 in an image | 28, 28, 28 | 28, 28, 28 | 28, 28, 28 |

At each scale, the two rows have identical RGB pixels in the new CLI,
direct output and Chrome. Comparing the final PDF rows found 549, 818
and 998 changed pixels. All were in the blur. The largest channel changes
were 2, 1 and 1 respectively.

### Checking the viewport

Use Chrome in a separate development environment with an empty profile.
Keep the sample next to a local HTML file with this content.

```html
<!doctype html>
<meta charset="utf-8">
<style>body { margin: 0 } img { display: block }</style>
<img src="filter-lengths.svg" width="256" height="160" alt="">
```

Capture just the 256 × 160 image to `filter-lengths.png` at each device
scale. Run `swiftdraw-diff check-png --scale 2 Tools/Corpus/filter-length-regions.json DIR`
on the 512 × 320 PNG directory, adjusting scale and directory for each
run. Opening the standalone SVG in a headless browser window set to
256 × 160 gave 26/28 at every scale. It shifted the middle shadow to
the right on the first row. Setting an explicit image viewport matters
when a drawing refers to the width of its viewport.

### Playing back hard edges

The [original PDF capture](filter-ringing.png) looked almost right.
A 1× render of the 2× page reduced a 384-pixel intermediate to
96 pixels. The source bitmap had only flat colors and transparency,
but playback introduced ringing. The first orange side measured
RGB (253, 161, 88) at x = 70 instead of (245, 156, 85).
[Vector playback](filter-vector.png) preserves both edges. For a single
opaque fill with zero blur, the shadow can use its translated outline
with the resolved flood paint. Strokes, partial source alpha, chains,
masks, clips, compositing groups and potentially cropped shadows keep
the original filter path. The renderer checks the available clearance
in the destination's precision, so even a one-unit offset near
16,777,216 can trigger clipping.

As for any two ordinary vector fills, a caller's preexisting graphics
context alpha acts on each paint. Use a transparency layer around a
drawing to fade the whole result. SVG opacity is handled within the
drawing.

## Three labels and two meanings of system-ui

The [first two labels](../../../../Samples.bundle/system-ui.svg) request
the [generic system font](https://www.w3.org/TR/css-fonts-4/#system-ui-def).
The first uses mixed case after an unavailable family. The second asks
for bold italic. The [third uses quotes](https://www.w3.org/TR/css-fonts-4/#font-family-prop),
which turn the keyword into a literal family name. On this Mac the literal
family was unavailable, so Courier came next.

| 2× image | First label | Bold italic | Quoted name |
| --- | --- | --- | --- |
| [Before](system-before.png) | 27–309 | 23–307 | 25–335 |
| [Native](system-after.png) | 26–271 | 25–341 | 25–335 |
| [WebKit](system-webkit.png) | 26–270 | 25–341 | 27–244 |
| [Chrome](system-chrome.png) | 26–271 | 24–342 | 27–245 |
| [resvg](system-resvg.png) | 27–309 | 23–307 | 25–335 |

These are inclusive horizontal ink bounds. Composite on white, convert to
8-bit gray with ImageMagick and count pixels below 160. Split the image
at y = 78 and 146. For Chrome use the [image viewport](#checking-the-viewport)
above with a 320 × 110 image. Both browsers gave the quoted name the
same narrow treatment as a generic family. Native kept the original
third row pixel for pixel. resvg showed the previous first two labels.

The comparison at a channel threshold of 32 flags a regression. The
WebKit difference fell from 75.60% to 30.43%, while the resvg
difference rose from 0% to 57.92%. The [ten checks](../../system-font-regions.json)
look at words, endings and clear margins separately. Before `b1e7f9a`
the CLI, direct drawing and PDF each passed eight. Afterwards each
passed ten at 1×, 2× and 3×. At each scale WebKit and Chrome passed
nine and resvg passed eight. Font outlines, hinting and weight can
change with OS releases. Review a change in endpoints alongside the
selected face.

## How long is a line?

[Four pairs of bars](../../../../Samples.bundle/normal-height.svg) compare
the line height of each rectangle's font with that of the root. Both
columns have the same width in the first row. In the next three, the
right side stays at 92. The left side changes to 112 for PingFang SC,
105 for Apple Color Emoji and 56 for a smaller system font.

| Mac render | Checks passed at each of 1×, 2× and 3× |
| --- | ---: |
| [Before](normal-before.png) | 9/16 |
| [After](normal-after.png) | 16/16 |
| [WebKit](normal-webkit.png) | 16/16 |
| [resvg](normal-resvg.png) | 8/16 |

The [checks](../../normal-height-regions.json) cover the interior and
clear space after each bar. The native figures apply to CLI output,
direct Core Graphics drawing and PDF replay. The 2× after image and
WebKit have identical pixels. The comparison from `4a7b390` to
`fba79f1` calls this a mixed result. The earlier base and resvg omit
all eight bars. The before image above comes from `4d4da75`, when
SwiftDraw used 1.2 times the font size.

### Measure a wider range of fonts

The [grid generator](compare-normal-lh.py) draws 234 black bars. Each is
one `lh` wide. For the test on macOS 27.2.1, each of 13 requested families
used 18 sizes from 8 to 80 CSS pixels. [WebKit](grid/webkit.png) returned
a white background. The [old](grid/old.png) and [new](grid/native.png)
native renders have transparency. After compositing on white the entire
new image matched WebKit.

| Difference from WebKit | 1.2 times size | Measured at size |
| --- | ---: | ---: |
| Mean absolute error in CSS pixels | 1.906 | 0 |
| Largest error in CSS pixels | 16 | 0 |
| Bars off by at least two CSS pixels | 87 | 0 |

[Across the families](grid/summary.tsv), 225 bars moved closer to the
reference and nine were unchanged. The largest correction was for
80-pixel PingFang SC. In the [raw table](grid/cells.tsv), divide each
ink total by 510 to obtain CSS pixels. One CSS pixel covers two device
pixels at full coverage. The script includes partial coverage at the
edge, checks the gutters and rejects blank or clipped rows.

Replay the archived data with Python 3.10 or newer and ImageMagick 7
from the repository root.

```sh
set -eu
review=Tools/Corpus/Review/Lengths
out=$(mktemp -d)
python3 "$review/compare-normal-lh.py" "$out" \
  --webkit-png "$review/grid/webkit.png" --old-png "$review/grid/old.png" \
  --native-png "$review/grid/native.png"
cmp "$out/cells.tsv" "$review/grid/cells.tsv"
cmp "$out/summary.tsv" "$review/grid/summary.tsv"
```

For fresh captures set `old` to the release swiftdrawcli from
`4d4da75`. Build the current CLI and the developer reference renderer
as in the [corpus instructions](../../README.md). Run all three on
the same Mac.

```sh
python3 "$review/compare-normal-lh.py" "$(mktemp -d)" \
  --webkit-render Tools/webkit-render/.build/release/webkit-render \
  --old-cli "$old" --native-cli .build/release/swiftdrawcli
```

For the grid SVG alone, pass just an empty output directory. This
test measures layout. It cannot prove a font was installed or identify
a substituted face. Font versions, platform rounding and fallback
choices can change these values. The [unit tests](../../../../SwiftDraw/Tests/LayerTree/LayerTree.NativeLineHeightTests.swift)
compare with local metrics and include private font data, explicitly
specified line heights, zero-length geometry and work limits.

### Two definitions with the same name

[Two families](../../../../Samples.bundle/normal-font-source.svg) each
have two rules with matching weight and style. The first family ends
with a rule that tries an unavailable source then Apple Color Emoji.
The second ends with Courier. In each row, the rectangle on the left
uses the composite family. The one on the right names the expected
face directly.

The [eight checks](../../normal-font-source-regions.json) look at both
the painted area and the space after it. At 1×, 2× and 3× the CLI,
direct drawing and PDF went from six to eight, WebKit passed eight
and resvg passed four. At 2× the [previous rendering](source-before.png)
swapped the two lengths on the left. The [current rendering](source-after.png)
and [WebKit](source-webkit.png) match pixel for pixel. [resvg](source-resvg.png)
left all four bars out.

The [font matching rules](https://www.w3.org/TR/css-fonts-4/#font-style-matching)
give later matching faces priority. Within a single rule, try its sources
in the order specified. Stop measuring as soon as the first usable face
is found. An embedded font later in the search need not be decoded for
that measurement.

### Two subsets with the same PostScript name

The [left column](../../../../Samples.bundle/font-subsets.svg) draws
letters on a path, with extra spacing and fitted to a specified width.
The right column draws the corresponding rectangles. Both fonts use
glyph ID 1. One font maps A to a tall stem, the other maps B to a short
bar. The middle row puts Courier first, through a CSS alias limited to
C through Z. It cannot supply either A or B.

| SwiftDraw at `cd5d39e` | With range and face selection |
| --- | --- |
| ![The top and bottom rows repeat stems. The middle row has ordinary letters.](subsets-before.png) | ![The two columns agree in all three rows.](subsets-after.png) |

At 1×, 2× and 3× the CLI, direct drawing and PDF went from 22/34 to
34/34 [checks](../../font-subsets-regions.json). The CLI matched
[WebKit](subsets-webkit.png) byte for byte at each scale.
[resvg](subsets-resvg.png) drew ordinary letters in all three rows.
It passed 15 checks at 1× and 14 at both larger scales. The 14 controls
on the right are independent of font support.

The [range descriptor](https://www.w3.org/TR/css-fonts-4/#unicode-range-desc)
limits the characters a face may supply. The font's character map can
narrow the selection further. SwiftDraw marks the chosen face in one
Core Text paragraph, then keeps that selection when placing individual
glyphs. A PostScript name cannot identify which of these two private
fonts owns an outline.

#### Reproduce the fonts and drawing

The [generator](../../font-subsets.py) uses fontTools 4.56.0 and no
source fonts. All outputs are checked in. From the repository root,
with that version installed, choose a fresh output directory.

```bash
(
    set -eu
    output="$(mktemp -d)/subsets"
    python3 -B Tools/Corpus/font-subsets.py "$output"
    cmp "$output/font-subsets.svg" Samples.bundle/font-subsets.svg
    cmp "$output/font-subsets-regions.json" Tools/Corpus/font-subsets-regions.json
    for font in SplitA.ttf SplitB.ttf; do
        cmp "$output/$font" "SwiftDraw/Tests/Test.bundle/$font"
    done
)
```

The [unit tests](../../../../SwiftDraw/Tests/LayerTree/LayerTree.SplitFontTests.swift)
compare every pixel of the thresholded ink mask with independent rectangles.
They reverse declaration order and exercise overlapping ranges, two explicit
families and ordinary text as well as the three position adjustments.
Upright text and inline XHTML labels get separate scan-line checks.

### Zero and water

In this [nine-row drawing](../../../../Samples.bundle/font-advance.svg),
the left bars use `ch`, `rch`, `ic` and `ric`. The right bars have fixed
widths from the Mac font metrics. The first row requests an alias limited
to capital letters. Courier supplies zero. The third and sixth rows
change the local family and size but use root units. The final three
exercise mixed and upright vertical text.

| SwiftDraw at `c3988e1` | Native advances at `f1cd446` |
| --- | --- |
| ![Seven of nine colored bars have the wrong length.](advance-before.png) | ![Each bar matches its control.](advance-after.png) |
| [WebKit at 2×](advance-webkit.png) | [resvg at 2×](advance-resvg.png) |

The [36 checks](../../font-advance-regions.json) sample the body of each
bar and the clear space beyond it. At 1×, 2× and 3× all three native paths
improved from 29 to 36. WebKit passed 36 and resvg 27. The largest raw
channel difference between native PNG and WebKit was one code value
out of 255 at every scale. The 2× sample comparison at threshold 32
moved from 2.33% to zero against WebKit and from 14.19% to 15.42%
against resvg. The resvg image is missing all nine unit bars.
The other 278 sample results were unchanged.

[CSS Values 4](https://www.w3.org/TR/css-values-4/#font-relative-lengths)
uses the glyph's advance along the inline axis. With Apple SD Gothic Neo
at 80 px, horizontal zero spans 50.4 px and 水 spans 69.2 px. Each spans
96 px when upright and vertical. For a 72 px Courier alias with only a
regular face, WebKit measured 43.21 px for both regular and synthetic
bold. Adding the renderer's extra 2 px of bold overpaint to `1ch` would
make every bar using that unit too long.

### Lowercase and capital heights

Each of the five colors in the [height drawing](../../../../Samples.bundle/font-heights.svg)
pairs a lowercase x with a capital. Above the line the heights use
`ex`, `rex`, `cap` and `rcap`. Below it they use explicit pixel values.
The pairs exercise root units inside a smaller font, inherited Courier,
a PingFang rule, an inline Menlo override and a local Courier alias.

| SwiftDraw at `c3988e1` | Native heights at `97f8e25` |
| --- | --- |
| ![All five upper pairs are short or incomplete.](heights-before.png) | ![All ten upper bars mirror their controls.](heights-after.png) |
| [WebKit at 2×](heights-webkit.png) | [resvg at 2×](heights-resvg.png) |

At each of 1×, 2× and 3× the native CLI, direct draw and PDF replay went
from 30 to 40 of the [40 region checks](../../font-heights-regions.json).
WebKit passed 40 and resvg passed 30. The largest native PNG difference
from WebKit was one channel level out of 255. The 2× score moved from
12.54% to zero against WebKit and 1.97% to 14.47% against resvg. The
resvg drawing omits seven upper bars and uses half an em for the other
three.

#### A size written in the sample's text

The comparison with `320517a` left 278 of 280 scores unchanged and
flagged [font-size-relative.svg](../../../../Samples.bundle/font-size-relative.svg)
as a regression. The tool judges text by resvg. Its score worsened from
16.35% to 22.44% while the WebKit difference fell from 6.65% to 1.12%.
Only the row reading “3ex 36” changed. The digits are part of the
drawing. They assume an x-height of half the font size.

| Earlier | Native | WebKit | resvg |
| --- | --- | --- | --- |
| ![36 px](relative-base.png) | ![37.65 px](relative-head.png) | ![37.65 px](relative-webkit.png) | ![36 px](relative-resvg.png) |

The [CSS definition of ex](https://www.w3.org/TR/css-values-4/#ex)
allows half an em when the x-height is impossible or impractical to
measure. Here the parent is Helvetica at 24 px. The top of the
lowercase x outline on this Mac is 12.55078125 px above the baseline.
To reproduce the check, make two copies of the original and replace
only `font-size="3ex"` with `font-size="36px"` and
`font-size="37.65234375px"`, respectively. Render all three at each
scale and compare the decoded RGBA pixels within each renderer. In
both SwiftDraw and WebKit the full original matched the 37.65234375 px
control exactly at all three scales. In resvg it matched 36 px at all
three. The native renderer keeps the measured size.

## Geometry and limits

[SVG 2 §8.9](https://www.w3.org/TR/SVG2/coords.html#Units) defines
percentage bases, including the normalized diagonal. By contrast, the
[viewport units](https://www.w3.org/TR/css-values-4/#viewport-relative-lengths)
use the outer viewport. A nested `viewBox` changes the local percentage
basis. Compute the font at the declaration, keep the document's root
font for `rem` and inherit a computed stroke width. The parser uses the
[CSS metric fallbacks](https://www.w3.org/TR/css-values-4/#font-relative-lengths)
for lengths when it cannot measure a glyph. A different typeface can
change a browser's results. The raw unit checks and the text shaper
exercise different parts of that behavior.
