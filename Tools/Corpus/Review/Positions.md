# Verifying positions against geometry in the same drawing

SwiftDraw [`4a5e656`](https://github.com/bbdev-codex/SwiftDraw/tree/4a5e656359125525537349b1478556d24d9f4af0)
passed both [checks](../check-positions.py) at 1×, 2× and 3× in the CLI,
direct drawing and PDF replay on macOS 27.2.1. The older `fe65e87` CLI
failed both at every scale. Each check uses a control in the artwork
itself, independent of any renderer's overall similarity score.

## A rule between pixels

The three panels in [filter-flood-hairlines.svg](../../../Samples.bundle/filter-flood-hairlines.svg)
use a filter region, a primitive subregion and ordinary rectangles.
All should show the same pair of lines. A [flood](https://www.w3.org/TR/filter-effects-1/#feFloodElement)
covers the resolved subregion. No source image contributes to these filters.

| At 2× | Rendered panels |
| --- | --- |
| SwiftDraw `fe65e87` | ![Filtered vertical lines disappear](Hairlines/fe65e87.png) |
| SwiftDraw `4a5e656` | ![Both filtered crosses match the control](Hairlines/4a5e656.png) |
| WebKit 22625.2.8.11.9 | ![The first two crosses have wider lines](Hairlines/webkit.png) |
| resvg 0.51.0 | ![One filtered line moves to one side and the other spans two solid columns](Hairlines/resvg.png) |

These PNGs show a sample authored for this fork under the [project license](../../../LICENSE.txt).
Compare each 72 × 80 unit panel with the third one in the same PNG, counting
pixels with any different RGBA channel. Each pair in the table gives
the counts for the first and second panels. Small differences can reflect
edge rounding. The additional channel check distinguishes them from lost
or fully opaque rules.

| Scale | `fe65e87` | `4a5e656` on each path | WebKit | resvg |
| --- | ---: | ---: | ---: | ---: |
| 1× | 204 / 204 | 0 / 0 | 204 / 204 | 204 / 204 |
| 2× | 412 / 412 | 0 / 0 | 817 / 817 | 412 / 412 |
| 3× | 616 / 616 | 0 / 0 | 1,548 / 1,548 | 474 / 616 |

The 0.35-unit yellow line straddles a pixel boundary. At 2× its width
is 0.7 pixels. Each adjacent column should receive 35% of the paint.
The paper has a red component of 24 and the line 246. Away from the
crossing, expect a red component of 24 + 0.35 × 222 ≈ 102 on both sides.

* Previously both filtered pairs read (24, 24). SwiftDraw now gives
  (101, 101) in all three panels. WebKit gives (246, 246) in the first
  two and (102, 102) in the third. resvg gives (246, 24), (246, 246)
  and (80, 80).
* For the 0.7-unit horizontal line the same check uses green. The new
  values are (176, 176) in every panel. A missing control or a whole
  image snapped to the pixel grid also fails.

With [the threshold of eight](Thresholds.md), the new CLI result is
slightly farther from both references than 0.31.0. We retained the flag.
The coverage test and independent PDF replay support the vector result.

## Position lists across a grapheme

In [text-scalar-positions.svg](../../../Samples.bundle/text-scalar-positions.svg)
the two rows should agree at x = 70, 116, 242 and 288. The lower accent
takes a slot, as do the joiner and laptop in the emoji. The
[SVG 2 layout algorithm](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm)
indexes addressable characters by code point while keeping the visible
cluster together. [The implementation notes](../../../Documentation/SVGText.md#text-content-and-positioning)
describe absolute and relative positions.

The test registers the two rows 53 units apart and compares the shapes
of each A and B. A pixel counts if it is opaque with red below 130. A
letter in the upper row must cover at least 100 square units and each
intersection must cover at least 85% of its union. At 2× the four overlaps
went from 23.4%, 0%, 0%, 0% to 98.4%, 98.8%, 98.4%, 98.8%. The lowest
new overlap was 90.4% at 1×. Removing the extra positions corresponding
to the accent, joiner and laptop before rendering with `fe65e87` also
reproduced all pixels of the new output at 2×.

There are two additional font-dependent checks. Look for the acute
over each e and the gold areas in the two faces. The 2× Mac render
gives 11 square units per accent and 462 and 148 for the faces.
WebKit placed the letters correctly but showed a laptop over the second
face. resvg separated the lower accent and used missing glyphs for the
emoji. The thresholds assume Helvetica and Apple Color Emoji. Check
installed fonts when reproducing on another machine. System emoji images
are omitted from this archive.

## A name above a port number

The [Gateway drawing](../../../Samples.bundle/foreign-object-flex-items.svg)
uses a flex column with two spans on the left and fixed boxes on the
right. The second span contains an italic number. The parser now applies
the [flex item rules](https://www.w3.org/TR/css-flexbox-1/#flex-items)
after the CSS cascade. Direct children get separate boxes. The number stays
with its prefix. See [supported label layout](../../../Documentation/ForeignObject.md#direct-children-of-a-flex-container).

| Previous fork at `4a5e656` | Fork at [`c835f81`](https://github.com/bbdev-codex/SwiftDraw/tree/c835f81c8baa7461d501cb72d9bfa23243022cfd) |
| --- | --- |
| ![Gateway and Port 80 clipped on the same line at left](Gateway/previous.png) | ![Two matching cards with the port under the name](Gateway/swiftdraw.png) |
| WebKit 22625.2.8.11.9 | resvg 0.51.0 |
| ![WebKit shows the same two labels in both cards](Gateway/webkit.png) | ![resvg draws two empty cards](Gateway/resvg.png) |

The [check](../check-positions.py) compares the RGBA panels at a horizontal
offset of 112 units. It also measures the name, the word “Port”, the
number and each background independently to catch identical but empty
cards. On macOS 27.2.1, SwiftDraw and WebKit passed at every scale.
The previous fork and resvg failed at each scale. Removing the same text
or filled region on both sides triggered the check in all 15 trials.

| Scale | Different channel values in previous CLI | Current CLI and direct | Current PDF | CLI vs WebKit at 32 | CLI vs resvg at 32 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1× | 11,009 | 0 | 3 | 0.017% | 34.29% |
| 2× | 43,000 | 0 | 4 | 0.000% | 34.21% |
| 3× | 96,094 | 0 | 4 | 0.000% | 34.35% |

The largest previous channel change within a pair was 234 of 255. Every
remaining difference in the PDF pair is one level. Direct and PDF replay
scored zero against one another after the standard blur and threshold on
black and white at all three scales. Each exported PDF was 15,218 bytes.

## A clip and a mask on a curved label

The [TIDE comparison](../../../Samples.bundle/textpath-bounds.svg)
uses a straight guide in the first two rows to isolate the effects of
a clip and a mask. Read **TI** on the first line, **DE** on the second.
On the third line all four letters turn with the guide. The blue and
orange meet between I and D. The right column uses fixed coordinates
for the same effects.

| Before at `c835f81` | [After at `49437cc`](https://github.com/bbdev-codex/SwiftDraw/tree/49437cc10b335c621582443d5153441ce674f7a0) |
| --- | --- |
| ![Both left labels leak and the colors restart on the curve](PathLabels/previous.png) | ![Both columns show TI, DE and the same two-color TIDE](PathLabels/swiftdraw.png) |
| WebKit 22625.2.8.11.9 | resvg 0.51.0 |
| ![WebKit turns part of I orange on both curves](PathLabels/webkit.png) | ![resvg keeps the blue I and the orange D](PathLabels/resvg.png) |

The left label needs the [box of the whole text](https://www.w3.org/TR/SVG2/text.html#TextElement).
Previously the renderer skipped the clip and mask and restarted the
gradient at a style change. WebKit passes the paired shape test but puts
orange on the I in both panels, so an independent color test matters.

## A right-to-left legend

In the [legend comparison](../../../Samples.bundle/foreign-object-flex-rtl.svg)
the first key belongs on the right of a row and on the right edge of
a column. The control places the keys in individual boxes.

| Before at `c835f81` | After at `49437cc` |
| --- | --- |
| ![Both flex layouts start at the left edge](RTL/previous.png) | ![Each blue A starts at the right edge](RTL/swiftdraw.png) |
| WebKit 22625.2.8.11.9 | resvg 0.51.0 |
| ![WebKit places both keys at the expected edges](RTL/webkit.png) | ![resvg leaves both panels empty](RTL/resvg.png) |

For both drawings, we measured each letter and colored box against
its control. At least 97% of the combined area must be shared. There
is a minimum area for every required feature and zero allowance for
the forbidden colors and clipped letters. In 60 negative controls we
removed each required mark or added a forbidden pixel on the left,
the right and both sides. All 60 triggered their intended checks.

| 2× CLI at threshold 32 | Before vs WebKit | After vs WebKit | Before vs resvg | After vs resvg |
| --- | ---: | ---: | ---: | ---: |
| TIDE | 36.11% | 15.97% | 27.36% | 0.00% |
| Legend | 34.18% | 0.00% | 35.95% | 35.95% |

All 20 regions passed for the CLI, direct drawing and PDF replay at
1×, 2× and 3×. The previous CLI failed 14 at each scale. See
[measurements and unblurred edges](../RESULTS.md#revision-49437cc)
and [sensitivity to the comparison threshold](Thresholds.md#curved-labels-and-right-to-left-keys).

## Parent fonts and nested lengths

The [script sample](../../../Samples.bundle/text-script-metrics.svg)
uses [Silkscreen](../Notices/Silkscreen-OFL.txt) with offsets of 450 up
and 140 down per 1,000 units. At a parent size of 40 the **N** rises
18, the next exponent rises a further 9 and the subscript in H₂O drops
5.6. The **m** stays on the same baseline as the **N** even though its
face changes. The right side specifies those positions directly.
See [script placement](../../../Documentation/SVGText.md#script-placement).

| Before at `49437cc` | After at `e3c83b3` |
| --- | --- |
| ![The upper letters and subscript crowd the main baseline](Scripts/previous.png) | ![All seven glyphs align with their controls](Scripts/swiftdraw.png) |
| WebKit 22625.2.8.11.9 | resvg 0.51.0 |
| ![WebKit drops the nested power and the m](Scripts/webkit.png) | ![resvg uses a fallback face and smaller offsets](Scripts/resvg.png) |

In the [nested length sample](../../../Samples.bundle/text-length-nested-spans.svg)
the two green letters keep a combined width of 56. That leaves 112
for the outer letters and gaps. Each pair of rows has a fitted first
row and a control 32 units below. The vertical rules are 56 units apart.
See [fitting nested spans](../../../Documentation/SVGText.md#fitting-nested-spans).

| Before at `49437cc` | After at `e3c83b3` |
| --- | --- |
| ![The top row ends early and the lower outer letters stay narrow](TextLength/previous.png) | ![All ten letters match the rows directly below them](TextLength/swiftdraw.png) |
| WebKit 22625.2.8.11.9 | resvg 0.51.0 |
| ![WebKit puts A over C and makes the lower group too wide](TextLength/webkit.png) | ![resvg clips the outer letters of the lower group](TextLength/resvg.png) |

The earlier CLI missed four of seven script regions and seven of ten
length regions at each of 1×, 2× and 3×. At `e3c83b3` all 17 passed
at each scale in the CLI, direct drawing and PDF replay. The check
requires a minimum ink area for every glyph before measuring overlap.
The [full replay](../RESULTS.md#revision-e3c83b3) also checks the four
positions changed in the existing Times sample.

## A space shared by two labels

The [mixed example](../../../Samples.bundle/textpath-mixed.svg) has
three labels in one text element. The station name sits on its own
straight baseline at `x="190"`. The indentation after its closing
`tspan` contributes one [space before the next path](../../../Documentation/SVGText.md#spaces-before-a-text-path).
At 20 units the parent font's space advances by 5.557 units. Centering
that whole chunk moves the lettering 2.778 units left.

The [HUB sample](../../../Samples.bundle/textpath-separator.svg)
makes this easier to see. The parent size is 72, with a 24-unit span.
The top row uses a newline and six spaces, the second preserves one
space and the third has none. The first two rows should line up
ten units left of the third. Gate 3 should stay put.

| At 2× | Central Station | HUB |
| --- | --- | --- |
| SwiftDraw `fd17514` | ![The center label is too far right](PathLabels/station-fd17514.png) | ![The first HUB is aligned with the last](PathLabels/hub-fd17514.png) |
| [SwiftDraw `2bb053e`](https://github.com/bbdev-codex/SwiftDraw/tree/2bb053eff09edb2e7f9b2902dcf3a4036652dc23) | ![The center label has moved left](PathLabels/station-2bb053e.png) | ![The top two labels now align](PathLabels/hub-2bb053e.png) |
| WebKit | ![WebKit station label](PathLabels/station-webkit.png) | ![WebKit aligns the first two rows](PathLabels/hub-webkit.png) |
| resvg | ![resvg station label](PathLabels/station-resvg.png) | ![resvg aligns the first two rows](PathLabels/hub-resvg.png) |

We tried removing just the whitespace before Central Station, just
the whitespace after it, and both. For independent controls, separate
the three labels into their own text elements. In one copy put a
preserved parent space after the station span. In the other omit it.
Compare the station pixels **within** each renderer. Use the band from
90 to 114 units with red below 168. The two curved labels have
their own bands. These bounds exclude the guide and the rounded corners.

* At all three scales the original station matched the preserved-space
  control exactly. Removing only the leading gap kept the same mask.
  Removing the trailing gap reproduced the no-space control. In the
  earlier SwiftDraw version every variant of the original matched the
  no-space control. Both references matched the corrected behavior.
* At 2× SwiftDraw's center moved from 190 to 187. The old and new
  masks differ at 1,591 pixels. In the PDF, only the horizontal
  coordinates in the station changed. The shifts of all 673 numbers
  matched the expected half-space within Quartz's rounding.
* The [ten HUB checks](../README.md#spaces-before-a-path) passed at
  1×, 2× and 3× in the CLI, direct bitmap, PDF replay and both references.
  The previous native renders failed two edge checks per scale.

The PNGs show original fork samples under the [project license](../../../LICENSE.txt).
The position check below uses Helvetica on macOS. It checks all three
ink areas, the width of the station and its midpoint within 0.9 units.

## Reproduction

Use the [Release binaries](../README.md) on macOS, with Python 3 and
ImageMagick 7. From the repository root run

```sh
set -eu
root=$(mktemp -d)
mkdir "$root/input"
for sample in filter-flood-hairlines text-scalar-positions foreign-object-flex-items \
              textpath-bounds foreign-object-flex-rtl text-script-metrics text-length-nested-spans textpath-mixed
do
  cp "Samples.bundle/$sample.svg" "$root/input"
done
cli=.build/release/swiftdrawcli
pdf_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-pdf-diff
for s in 1 2 3
do
  mkdir "$root/cli-$s"
  for svg in "$root/input/"*.svg
  do
    name=$(basename "$svg" .svg)
    "$cli" "$svg" --format png --scale "${s}x" --output "$root/cli-$s/$name.png"
  done
  "$pdf_tool" --scale "$s" --filter-downsampling 4 --out "$root/pdf-$s" "$root/input"
  python3 -B Tools/Corpus/check-positions.py --flex-items --label-bounds --fitted-text --path-spacing "$root/cli-$s" \
    "$root/pdf-$s/direct" "$root/pdf-$s/pdf"
done
```

For a reference, pass `$root/input` to [`swiftdraw-diff report`](../../swiftdraw-diff)
with the same scale, `--resvg` and a fresh output directory. Inspect each
reference with the same script. Nonzero exits for the two references
are expected on this host. For historical checkouts use the matching
fixture list and flags from that revision.
