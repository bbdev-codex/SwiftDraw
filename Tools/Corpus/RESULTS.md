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

## Revision d4ec609

The serial rerun used a release build of `d4ec609`, the same host, font
settings and reference versions as the baseline. [The paired comparison](README.md#comparing-separate-runs)
verified byte-for-byte agreement of the 1,820 resvg inputs and all available
reference PNGs between the reports. The checks below measure SwiftDraw.

| Set | Size | SwiftDraw images | WebKit below 1% | resvg below 1% | Region checks |
|---|---:|---:|---:|---:|---:|
| Core | 1× | 25/25 | 21/25 | 18/25 | 153/153 |
| Core | 2× | 25/25 | 20/25 | 18/25 | 153/153 |
| Core | 3× | 25/25 | 22/25 | 18/25 | 153/153 |
| W3C static selection | 1× | 40/41 | 31/40 | 33/40 | 23/23 |
| W3C static selection | 2× | 40/41 | 36/40 | 34/40 | 23/23 |
| W3C static selection | 3× | 40/41 | 36/40 | 34/40 | 23/23 |
| Markdown and Inkscape | 1× | 3/3 | 2/3 | 1/3 | 33/33 |
| Markdown and Inkscape | 2× | 3/3 | 2/3 | 0/3 | 33/33 |
| Markdown and Inkscape | 3× | 3/3 | 2/3 | 0/3 | 33/33 |
| resvg | 2× | 1,814/1,820 | 1,369/1,813 | 1,592/1,813 | 28/28 |

The 12 individual resvg inputs with region checks also passed all 28 at
1× and 3×. The [six text samples](README.md#text-and-label-samples)
passed 75/75 at each resolution. The [stress tests](README.md#large-and-malformed-inputs)
produced six 960 × 540 images and rejected each of the five malformed or
over-limit documents with exit 70 and no output. At 1×, 2× and 3× all six
valid images were within 1% of both references.

All 32 omitted or misplaced features in the core set recovered at all
three scales. The smaller number of images matching resvg reflects the
restored XHTML labels, which resvg omits. The three Mermaid diagrams
retain all seven labels and all three arrowheads each. On Mermaid 12 at
2×, the difference from WebKit was 7.34%. Highlighted pixels trace the
filtered box outlines. The 6% shadow and labels are present. On the
international sample, remaining differences include CJK outlines and
single-pixel positioning in several scripts. Check glyph shapes and
shaping by eye in addition to the coverage checks.

### External comparison

The [review table](resvg-d4ec609.tsv) records the individual before and
after scores for 169 images. Counting either available reference, matches
increased from 1,563 to 1,731 of 1,820. Of the 81 baseline cases where
both references agreed within 1% and SwiftDraw missed both, 79 now match
at least one reference. These include 27 filters, 18 structure cases,
18 text cases, 13 painting cases and three masking cases. No new
disagreement of this kind appeared.

| Classification across 1,820 inputs | 0.31.0 | d4ec609 |
|---|---:|---:|
| Both references available, at least one match | 1,562 | 1,730 |
| Both references agree, neither matches SwiftDraw | 81 | 2 |
| All three renderings differ | 173 | 80 |
| Only one comparison available | 3 | 2 |
| No SwiftDraw image | 1 | 6 |

The two remaining cases where the references agree are unchanged.
WebKit and resvg insert a marker in the middle of a single arc and ignore
`side="right"` on a text path. The [review probes](README.md#inspecting-disagreements)
check the SVG semantics directly. Both SwiftDraw versions passed all
five arc checks at every scale. Both references failed the two that
require clear space beside the intermediate point. The path-side checks
test the position of the first and last words and two regions on the
opposite side. See the [path layout notes](../../Documentation/SVGText.md)
and [marker analysis](#geometry).

Three improvements moved farther from a reference under the paired
comparison rule. In `with-gradient-on-text-decoration-in-use`, the
underline now shows the declaring element's green-to-blue gradient while
the child span remains black. In `rotate-with-multiple-values-underline-and-pattern`,
a patterned underline follows the rotated letters. In `very-long-text`
the green label following a full text path is visible again. Its exact
offset from the endpoint differs across engines. The five review images
together passed 17/23 checks on 0.31.0 and 23/23 on d4ec609 at every scale.

The six rejected resvg inputs contain four internal DTD subsets, a
negative root dimension and a zero-sized root. In the W3C selection
`text-fonts-01-t` now completes, while `coords-viewattr-01-b` uses internal
entities and is rejected. These cases are retained in the denominators
for image production. The [input policy](../../Documentation/ResourceLimits.md)
allows public and system doctype declarations and excludes internal
subsets. The resvg suite still has one image without a usable WebKit
reference and one without a resvg reference among the rendered files.

### Remaining investigations at d4ec609

* The 80 three-way differences span 56 text, 15 filter, five painting,
  two paint server, one masking and one structure case. Their names and
  scores are in the review table. The references disagree, so the
  count alone cannot establish the number of rendering defects.
* Check malformed paint server coordinates and negative radii.
  `invalid-coordinates-via-href` loses its whole gradient. In
  `negative-r` the two references paint different solid colors and
  SwiftDraw renders a ramp.
* Compare displacement maps with uniform and semitransparent inputs.
  Recheck the invalid convolution kernel target, transformed tiles and
  spot lighting against the relevant primitive definitions.
* Text work still includes mixed scripts, RTL layout in vertical text,
  whitespace around paths, closed paths and font selection. A high pixel
  score can reflect antialiasing or entirely different fonts. The probes
  have limited coverage of punctuation, letter spacing and spelling.
* Four W3C drawings include relative raster resources. Images that rely on
  those resources remain incomplete under the embedded-data-only policy,
  even when the targeted geometry and text checks pass.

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
`0c36539` renderer unchanged. Use the current fixture for both runs. Check
the saved PNGs with `swiftdraw-diff check` from `468ad86` or later and the
current [paint manifest](paint-regions.json) to include the black background.
All 12 checks over white and all 8 over black passed with direct drawing.
Only the two regions outside the overlays passed on each background in the
earlier PDF.

| Scale | Earlier on white | Earlier on black | 43e8b62 on white | 43e8b62 on black |
|---|---:|---:|---:|---:|
| 1× | 64.51% | 66.70% | 0.00% | 0.00% |
| 2× | 64.27% | 66.34% | 0.00% | 0.00% |
| 3× | 64.28% | 66.52% | 0.00% | 0.00% |

After the fix both drawing paths passed all 20 checks at every scale.
WebKit, resvg and SwiftDraw 0.31.0 also passed all 12 checks over white
in direct drawing at 2×. The percentages use the normal blur and channel threshold. A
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

### Gradient templates and invalid radii

The [two new samples](README.md#gradient-templates-and-invalid-radii)
and two [resvg test cases](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests/tests/paint-servers)
account for all four changed images in a 30-file comparison at 2×. The
other 26 images had no changed pixels. Each column gives the percentage
of differing ink pixels before and after the two fixes, measured against
WebKit 22625.2.8.11.9 and the resvg 0.51.0 CLI.

| SVG | WebKit at 0.31.0 | WebKit at 4bfa22c | resvg at 0.31.0 | resvg at 4bfa22c |
|---|---:|---:|---:|---:|
| [Gradient coordinates](../../Samples.bundle/gradient-coordinate-recovery.svg) | 66.64% | 0.00% | 66.64% | 8.12% |
| [Invalid coordinates via href](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/paint-servers/linearGradient/invalid-coordinates-via-href.svg) | 90.96% | 0.00% | 90.96% | 68.34% |
| [Radial fallback](../../Samples.bundle/gradient-radius-recovery.svg) | 32.89% | 33.32% | 11.27% | 31.91% |
| [Negative radius](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/paint-servers/radialGradient/negative-r.svg) | 70.49% | 90.96% | 87.38% | 90.96% |

A missing coordinate can come from the referenced gradient under
[SVG 2 §14.1.1](https://www.w3.org/TR/SVG2/pservers.html). An explicitly
malformed coordinate takes its initial value under
[§4.2](https://www.w3.org/TR/SVG2/types.html). WebKit follows that
distinction in both cases. resvg inherits the malformed coordinates
from the template, which accounts for the remaining disagreement.

A negative numeric radius parses as a length. [SVG 2 §14.2.3](https://www.w3.org/TR/SVG2/pservers.html)
defines this radius as an error. SwiftDraw resolves the template chain
first, then treats a remaining negative radius as an unusable paint
server. It uses the authored fallback or leaves the area unpainted.
WebKit paints the first stop and resvg paints the last. Both negative
cases therefore scored worse against both engines. A corrected radius
on the referencing gradient still works, and zero keeps the last stop.

SwiftDraw 0.31.0 passed 5 of the [11 checks](gradient-recovery-regions.json),
WebKit passed 10, resvg passed 7 and `4bfa22c` passed all 11. At `f92222e`
both direct drawing and PDF replay passed all 11 at 1×, 2× and 3×. Both
samples scored zero on white and black at all three scales.

### Repeated masks

The [repeated mask probe](README.md#small-shapes-on-a-large-page)
draws twelve 76 × 84 shapes per row on a 960 × 540 canvas. At `43e8b62`
each mask used a full page of 1920 × 1080 points at two samples per
point on each axis. That cost 8,294,400 pixels per mask. At `38ad1ad`
the renderer cropped each mask to a padded clip. At `f92222e` it used
the exact rectangular fill bounds for this case, where all later fills
stay inside one rectangle aligned to device pixels. Strokes, rotated
masks and fills extending past the rectangle retain the conservative clip.

| Twelve masks at 1× | 43e8b62 | 38ad1ad | f92222e |
|---|---:|---:|---:|
| PDF bytes | 947,652 | 47,601 | 28,989 |
| Distinct mask pixels stored in the PDF | 99,532,800 | 1,025,024 | 102,144 |
| Peak resident bytes for the comparison tool | 228,540,416 | 44,122,112 | 47,693,824 |

With 72 masks the PDF fell from 182,056 bytes at `38ad1ad` to 116,577
at `f92222e`. Peak resident memory fell from 66,830,336 to 49,659,904
bytes. Both final pages reuse one 304 × 336 grayscale image. This count
measures distinct images stored by Quartz. SwiftDraw still charges
[sampling work](../../Documentation/ResourceLimits.md) for each allocation.
These are single runs of the serial process including parsing, direct
drawing, PDF export, replay and scoring, using debug library objects and
an optimized comparison tool. Peak memory and compression vary by system.
Direct PNGs remained byte-identical for each page across revisions.

The [33 checks](mask-regions.json) caught a defect that the 1% page
threshold missed at all three scales. With padding, the bottom row of
the green ring faded to alpha 147, 165 and 183 at 1×, 2× and 3×. The
exact bounds restored alpha 204 throughout this edge. Direct drawing
passed 33/33 each time. PDF replay went from 27/33 to 33/33 each time.
The [renderer tests](../../SwiftDraw/Tests/Renderer/CGMaskRegionTests.swift)
also cover the clear hole, disjoint mask and protruding marks.

The direct comparison of eight mask samples against 0.31.0 at 2× showed
no changed pixels. WebKit and resvg passed all 21 checks over white. The
remaining 12 use a black background and require native PNGs with alpha.

### Text paint, blending and the viewport

At `f92222e` the [51 checks](replay-regions.json) passed in both native
drawing paths at 1×, 2× and 3×. They include gradients across text runs,
the clipped word, patterned outlines, blend strength at three positions,
group isolation and opacity, the translucent margins and white cross
on the viewport sample. The two text samples use Helvetica and Times
on macOS. Review glyph shapes separately when the installed fonts vary.

Across all five samples the largest 1× differences occurred on
[the blend bands](../../Samples.bundle/blend-coverage.svg), at 0.031%
on white and 0.031% on black. Both scores were zero on all five at
2× and 3×. Expanding to the eight mask and two gradient recovery
samples brings the total to 15 images with 95 checks on nine of them.
The largest difference at 1× was 0.8405% over black on
[mask.svg](../../Samples.bundle/mask.svg). Every score at 2× and 3×
remained zero under the normal channel threshold.

### Pattern placement after a context flip

At `024aff1`, the CLI passed all [16 pattern checks](pattern-regions.json)
at 1×, 2× and 3×. Both native paths passed just 3/16 at each scale, yet
every difference score between them was zero. In the
[checkerboard](../../Samples.bundle/pattern.svg), the top left was
`#292929` instead of `#404040`. In the [translated panel](../../Samples.bundle/pattern-offset-panel.svg)
the amber bands appeared at the bottom of the tiles. WebKit and resvg
passed all 13 checks over white. The other three require alpha.

The direct bitmap and PDF page both applied a vertical flip before
recording the coordinate system used by Core Graphics for pattern tiles.
Saving the [initial transform](../../Documentation/ResourceLimits.md)
first restored all 16 checks on each path at all three scales. The
[review checks](review-regions.json) also caught this on the final
rotated underline in `rotate-with-multiple-values-underline-and-pattern`.
At 2× the green coverage there rose from 1.36% to 7.95% on both paths.
All 23 review checks passed after the fix at all three scales.
