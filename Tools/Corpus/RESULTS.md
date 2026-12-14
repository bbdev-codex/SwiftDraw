# Visual comparison results

## Baseline

SwiftDraw 0.31.0 (`9bbffd2`) was measured on macOS 27.2.1 (26B131)
against WebKit 22625.2.8.11.9 and resvg 0.51.0 using the
[corpus workflow](README.md). The comparison used the default 1,024-point
limit, system fonts, font smoothing off, and the same inputs for all engines.
For the full resvg suite the tool used 1,350 sibling PNGs and 469 CLI
attempts, falling back to the CLI for text or unsuitable PNGs.

The two pixel columns count images scoring below 1% difference out of the
images actually compared with that reference. The last column counts
candidate region checks that passed, including missing checks in the
denominator. Only selected images in the external suites have region checks.

| Set | Size | SwiftDraw images | WebKit below 1% | resvg below 1% | Region checks |
|---|---:|---:|---:|---:|---:|
| Core | 1× | 25/25 | 17/25 | 21/25 | 121/153 |
| Core | 2× | 25/25 | 17/25 | 21/25 | 121/153 |
| Core | 3× | 25/25 | 18/25 | 21/25 | 121/153 |
| W3C static selection | 2× | 40/41 | 32/40 | 32/40 | 17/23 |
| Markdown and Inkscape | 2× | 3/3 | 2/3 | 0/3 | 33/33 |
| resvg | 2× | 1,819/1,820 | 1,258/1,818 | 1,461/1,817 | 6/28 |

## Interpreting differences

* On the core set, WebKit passed all 153 checks at each scale. SwiftDraw and
  resvg both omitted **all 21** Mermaid labels and agreed to within 0.01% of
  each other on the three diagrams at 2×. A check for each label reveals the
  omissions. SwiftDraw also replaced two bold draw.io headings with regular
  weight, failed six Arabic and Hebrew positioning checks, and missed three
  emoji. resvg passed 119/153, missing XHTML labels, draw.io box colors, RTL
  alignment and the embedded Silkscreen face.
* In the W3C set, `text-fonts-01-t` stalled in Core Text font activation.
  The CLI was stopped without installing a font. Its four checks were
  unavailable. Two additional failures, `styling-pres-01-t` and
  `styling-elem-01-b`, were confirmed against the assertions in the SVGs,
  both reference engines and [SVG 2 styling](https://www.w3.org/TR/SVG2/styling.html).
  An invalid priority in a presentation attribute and a stylesheet in an
  unknown language both incorrectly changed the color of a rectangle.
* The field diagrams illustrate how a fractional viewport and outline
  placement can shift many edge pixels. The polygon drawing differed 13.24%
  from WebKit but only 2.27% from resvg at 2×. The sequence diagram matched
  WebKit within 0.01% while differing 15.94% from resvg. All three engines
  retained the checked text, arrowheads, polygons, labels and gradient regions.
* In the full resvg set, both references agreed within 1% and SwiftDraw
  differed by at least 1% from both in 81 cases. These included 27 filter,
  19 text, 18 structure, 14 painting and three masking cases. The selected
  probes preserve examples including missing embedded images, empty clipping
  geometry, rotated caps on zero-length strokes and incorrectly calibrated
  dashes. These counts identify investigation targets. Browser image loading
  restrictions, installed fonts and intentional rejection of invalid input
  must also be considered.
* The zero-sized root in `structure/svg/zero-size` yielded no SwiftDraw
  output. Other comparison gaps involved WebKit's `structure/systemLanguage/on-svg`
  and resvg's `structure/svg/negative-size` and `structure/svg/not-UTF-8-encoding`.
  These are excluded only from the applicable pixel denominators above.

## Reviewed reference disagreements

### Text samples

On revision `c598f92`, the default text comparison flagged three changes
against resvg. All three images matched WebKit within 0.42% at 2×. Replaying
the same PNGs through [36 targeted checks](sample-regions.json) distinguished
the expected improvements from lost content.

| Sample at 2× | SwiftDraw 0.31.0 | SwiftDraw c598f92 | WebKit | resvg |
|---|---:|---:|---:|---:|
| XHTML flex labels | 0/6 | 6/6 | 6/6 | 0/6 |
| Color glyphs | 10/17 | 17/17 | 17/17 | 6/17 |
| Bidirectional anchors | 9/13 | 13/13 | 13/13 | 7/13 |

Both SwiftDraw `c598f92` and WebKit also passed all 36 at 1× and 3×.
The two XHTML labels each gained a bold heading, a second line and a gap
between the lines. The globe, compass and sailboat regained their colors.
The Arabic start and Hebrew end moved to their intended sides of the axis.
On this host resvg chose the single-line SVG alternatives, rendered rows of
missing-glyph boxes and reversed the two RTL anchors. Font availability is
part of the environment for reproducing these observations.

A fourth sample exercises [SVG text length adjustment](https://www.w3.org/TR/SVG2/text.html#TextElementLengthAdjustAttribute)
on two curved paths. At 2×, SwiftDraw `8ebdade` differed from WebKit by
56.46% and resvg by 56.30%. Both references rendered the labels at their
natural widths. The two centered labels each request `textLength="250"`. The first label should stretch the glyphs and
adjust their spacing. The second should change the spacing alone. Checks
for both ends, internal gaps and the widths of the vertical “l” strokes
verify these distinctions. SwiftDraw `8ebdade` passed all 12 additions.
The baseline and each reference passed three.

| All four samples | SwiftDraw 0.31.0 | SwiftDraw 8ebdade | WebKit | resvg |
|---|---:|---:|---:|---:|
| 1× | — | 48/48 | 39/48 | 16/48 |
| 2× | 22/48 | 48/48 | 39/48 | 16/48 |
| 3× | — | 48/48 | 39/48 | 16/48 |

### Geometry

* In `painting/marker/on-ArcTo`, both references draw an extra arrow at
  an internal curve subdivision. The SVG path contains one moveto and
  [one elliptical arc segment](https://www.w3.org/TR/SVG2/paths.html#PathDataEllipticalArcCommands).
  The [marker positioning rules](https://www.w3.org/TR/SVG2/painting.html#VertexMarkerProperties)
  place mid markers at intermediate vertices. SwiftDraw keeps the two
  authored endpoints, as checked by `LayerTreeMarkerTests.arcIsOneSegment`.
* With `pathLength="0"` and `stroke-dasharray="0 10"`, a round line cap
  produces a dot at the start of the line. The [path length rules](https://www.w3.org/TR/SVG2/paths.html#PathLengthAttribute)
  keep the first zero dash and extend the gap beyond the line. WebKit
  painted a continuous stroke. SwiftDraw `7025fbf` matched resvg's dot
  with 0.00% difference at 2×.
* In `stroke-square-points`, two subpaths of the same translucent stroke
  overlap. The overlap has the same opacity as the rest of the line in
  SwiftDraw `0bf25c3` and resvg. WebKit produced a darker patch. The SwiftDraw
  pixel test checks the overlap and the neighboring stroke at 50% opacity.

## Native PDF comparison

The [PDF replay tool](README.md#comparing-native-pdf-output-with-direct-drawing)
compares two ways of drawing the same parsed document. At `0c36539` the
25 core fixtures passed all 153 region checks with direct drawing at 2×.
Replaying the exported pages lost the blue fill on two badges. Their
10%-opacity highlights covered the base colours completely. The docs
badge differed at 76.92% of ink pixels on white and the verified badge
at 81.08%. Both kept their labels. All 48 supplemental text checks, 23
W3C checks and 33 field-diagram checks passed in both drawing paths.

An isolated [gradient fixture](../../Samples.bundle/gradient-alpha-overlay.svg)
includes both a constant highlight and varying stop alpha. Each row compares
direct drawing to the same page size at a different output resolution.
Build the probe at `46f90b2` for the earlier result. It contains the
`0c36539` renderer unchanged. Use the current fixture and manifest for
both runs. All 12 [colour checks](paint-regions.json) passed with direct
drawing. Only the two outside the overlays passed in the earlier PDF.

| Scale | Earlier on white | Earlier on black | 43e8b62 on white | 43e8b62 on black |
|---|---:|---:|---:|---:|
| 1× | 64.51% | 66.70% | 0.00% | 0.00% |
| 2× | 64.27% | 66.34% | 0.00% | 0.00% |
| 3× | 64.28% | 66.52% | 0.00% | 0.00% |

After the fix both drawing paths passed all 12 checks at every scale.
WebKit, resvg and SwiftDraw 0.31.0 also passed all 12 in direct drawing
at 2×. The percentages use the normal blur and channel threshold. A
score of zero still allows small pixel differences.

At 43e8b62 the 25 core inputs passed all 153 checks in both paths at
each scale. In 74 of 75 comparisons both scores were below 1%. At 1×,
the right edges of the two end boxes in the Mermaid 12 diagram differed
by a pixel, scoring 1.51% on white. The seven labels and arrowheads
remained present. At 2×, all 23 previously flagged renderable samples
also scored below 1%, including translucent gradients, blue strokes
inside masks and a shifted convolution kernel. The intentionally malformed
sample remains outside that count.

The W3C probes cover specific shapes and text. Four W3C files also use
relative raster links. The loader reports missing content for these even
when the probed features pass. The native tool keeps these files in the
review list and never follows the links.

Opacity ramps add storage to a PDF. Measure the clip in device coordinates
before sizing that mask. For example, enclosing a rotated gradient in a box
in gradient space and enclosing the transformed box a second time produced
a 1792 × 1792 mask on a 512 × 512 page of `smile.svg` in an early build.
Reading the clip in device space reduced the largest mask to 898 × 898 at
the same sampling rate. The page shrank from 3,289,844 to 1,023,089 bytes.
Both corrected pages scored below 1% on both backgrounds at 2×.
