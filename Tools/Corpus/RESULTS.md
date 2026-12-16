# Visual comparison results

See [nested images, pattern tiles and CSS](#revision-fde96e2),
[drawings with rejected shapes](#revision-987b005),
[spacing before a text path](#revision-2bb053e),
[accessible badge names](#revision-fd17514),
[script metrics and nested text](#revision-e3c83b3),
[path labels and RTL flex layout](#revision-49437cc),
[separate flex items](#revision-c835f81),
[Unicode positioning and thin lines](#revision-4a5e656),
[marker colors and geometry](#revision-fe65e87),
[opacity at fractional edges](#revision-aa55743),
[smoothing on mixed shapes](#revision-9a946cb),
[crisp edges and PDF playback](#revision-b39a85e),
[the dash panel and transparent labels](#revision-208f0d4),
[nested and inactive viewports](#revision-c94a862),
[composition and hidden geometry](#revision-a62413b),
[font selection and fitted Ibex results](#revision-c156ca7),
[the raster verification](#revision-15967f1),
[the visibility checks](#revision-9dc19d8),
[the earlier diagnostic controls](#revision-6a6c294),
[the native run and sample comparisons](#revision-e67ff0e) and
[the earlier full CLI and native measurements](#revision-8ba0bbe).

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

See the [Mermaid images and per-label measurements](Review/Mermaid/)
for the original and current behavior across all three scales.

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

## Revision 8ba0bbe

This run uses SwiftDraw `8ba0bbe7d053aa8166786468fa23a0bba01dfdd4`,
[WebKit](https://webkit.org/) 22625.2.8.11.9 and
[resvg 0.51.0](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests)
on macOS 27.2.1 (26B131). Each tool ran serially with system fonts and
font smoothing disabled for the [reference comparisons](README.md).
See the [image gallery](Replay/README.md), [per-file scores](Replay/scores.tsv)
and [paired external cases](resvg-8ba0bbe.tsv).

The CLI renders each SVG for comparison with the two references. The
WebKit and resvg columns count scores **below 1%** among available
comparisons. The native tool draws a transparent bitmap and replays a
PDF of the same drawing. A page counts in the PDF below 1% column only
when both white and black backgrounds pass. All three paths have their
own region checks. An unavailable check stays in its denominator.

| Set | Scale | CLI images | WebKit | resvg | CLI checks | PDF images | PDF below 1% | Bitmap checks | PDF checks |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Core | 1× | 25/25 | 21/25 | 18/25 | 153/153 | 25/25 | 24/25 | 153/153 | 153/153 |
| Core | 2× | 25/25 | 20/25 | 18/25 | 153/153 | 25/25 | 25/25 | 153/153 | 153/153 |
| Core | 3× | 25/25 | 22/25 | 18/25 | 153/153 | 25/25 | 25/25 | 153/153 | 153/153 |
| Samples | 1× | 243/244 | 201/243 | 188/243 | 249/249 | 243/244 | 235/243 | 249/249 | 249/249 |
| Samples | 2× | 243/244 | 204/243 | 190/243 | 249/249 | 243/244 | 243/243 | 249/249 | 249/249 |
| Samples | 3× | 243/244 | 209/243 | 189/243 | 249/249 | 243/244 | 242/243 | 249/249 | 249/249 |
| W3C | 1× | 40/41 | 31/40 | 33/40 | 23/23 | 40/41 | 39/40 | 23/23 | 23/23 |
| W3C | 2× | 40/41 | 36/40 | 34/40 | 23/23 | 40/41 | 40/40 | 23/23 | 23/23 |
| W3C | 3× | 40/41 | 36/40 | 34/40 | 23/23 | 40/41 | 40/40 | 23/23 | 23/23 |
| Field diagrams | 1× | 3/3 | 2/3 | 1/3 | 33/33 | 3/3 | 3/3 | 33/33 | 33/33 |
| Field diagrams | 2× | 3/3 | 2/3 | 0/3 | 33/33 | 3/3 | 3/3 | 33/33 | 33/33 |
| Field diagrams | 3× | 3/3 | 2/3 | 0/3 | 33/33 | 2/3 | 2/2 | 16/33 | 16/33 |
| Text and marker review | 1× | 5/5 | 0/5 | 0/5 | 23/23 | 5/5 | 5/5 | 23/23 | 23/23 |
| Text and marker review | 2× | 5/5 | 0/5 | 0/5 | 23/23 | 5/5 | 5/5 | 23/23 | 23/23 |
| Text and marker review | 3× | 5/5 | 0/5 | 0/5 | 23/23 | 5/5 | 5/5 | 23/23 | 23/23 |
| Selected resvg | 1× | 12/12 | 11/12 | 11/12 | 28/28 | 12/12 | 11/12 | 28/28 | 28/28 |
| Selected resvg | 2× | 12/12 | 12/12 | 12/12 | 28/28 | 12/12 | 12/12 | 28/28 | 28/28 |
| Selected resvg | 3× | 12/12 | 12/12 | 11/12 | 28/28 | 12/12 | 12/12 | 28/28 | 28/28 |
| Valid stress inputs | 1× | 6/6 | 6/6 | 6/6 | — | 6/6 | 6/6 | — | — |
| Valid stress inputs | 2× | 6/6 | 6/6 | 6/6 | — | 6/6 | 6/6 | — | — |
| Valid stress inputs | 3× | 6/6 | 6/6 | 6/6 | — | 6/6 | 6/6 | — | — |
| Full resvg | 2× | 1,814/1,820 | 1,366/1,813 | 1,599/1,813 | 51/51 | 1,813/1,820 | 1,812/1,813 | 51/51 | 51/51 |

The full resvg row includes the 12 selected and five review inputs above.
For resvg the full run uses 1,350 reference PNGs and 469 CLI attempts.
The smaller runs use the resvg CLI alone for that comparison. The [W3C rows](https://www.w3.org/Graphics/SVG/Test/Overview.html)
cover a static selection. The field diagrams come from
[lowRISC Ibex](https://github.com/lowRISC/ibex/blob/9e035cd6f950fd7481bffec9ddc61727295c1fdf/doc/03_reference/images/blockdiagram.svg)
and the [calculus](https://github.com/d2l-ai/d2l-en/blob/23d7a5aecceee57d1292c56e90cce307f183bb0a/chapter_preliminaries/calculus.md)
and [sequence](https://github.com/d2l-ai/d2l-en/blob/23d7a5aecceee57d1292c56e90cce307f183bb0a/chapter_recurrent-neural-networks/sequence.md)
chapters of *Dive into Deep Learning*. The six valid [stress cases](README.md#large-and-malformed-inputs)
also produced 960 × 540 CLI images at 1×. Five malformed or over-limit
inputs exited with code 70 and left no output.

### Reference comparison at 2×

[Pairing identical inputs and references](README.md#comparing-separate-runs)
with SwiftDraw 0.31.0 gives 1,735 matches against either available engine,
up from 1,563 of 1,820. Of the 81 baseline misses where the two references
agreed, 79 now match at least one. There are no new misses of that kind.
The two remaining cases are the [middle marker on a single arc](#geometry)
and [the side of a text path](../../Documentation/SVGText.md#reference-differences-worth-checking).
All 23 [review checks](review-regions.json) pass on the CLI, bitmap and PDF
at all three scales.

The [165 cases for review](resvg-8ba0bbe.tsv) include 76 three-way
disagreements, six rejected SVGs and two cases with only one usable
reference. Six rows moved farther from a reference by the paired rule.
The [negative radius](#gradient-templates-and-invalid-radii) uses the
authored fallback or no paint. [Arabic offsets and rotations](../../Documentation/SVGText.md#mixed-direction-comparison)
affect two rows. The other three cover a gradient underline, a rotated
patterned underline and the label after a full text path. See the
[earlier review](#external-comparison) for these three.

Compared with `024aff1`, five [convolution cases](../../Documentation/FilterRendering.md#convolution-and-pdf-replay)
moved from agreement with WebKit to agreement with resvg. They use a
zero divisor or missing, empty, short or long coefficient lists. The
number matching either reference stayed the same.

### Missing content and unavailable comparisons

* The native reports flag missing content in `render-groups-01-b`,
  `struct-symbol-01-b`, `struct-use-01-t` and `text-bidi-01-t`. Their relative
  PNG links point to `sign.png`, `struct-symbol-01.png`, `20x20.png` and
  `inline2.png` respectively. A matching pair of native images can omit the
  same external content. Keep these four W3C cases under review even
  when all measured regions pass.
* The sample bundle includes deliberately malformed `invalid.svg`.
  W3C `coords-viewattr-01-b` uses an internal DTD subset. In the full
  resvg run the CLI rejects four internal DTD subsets and two invalid
  root sizes, one zero and one negative. See [input limits](../../Documentation/ResourceLimits.md).
* The full resvg run flags 25 native inputs for missing content. These
  include 20 image cases with file, URL or recursive references, one
  marker containing an image, three invalid or missing text-path links
  and an external `tref`. No page went from fully transparent to visible
  or the reverse between the two native paths.
* The seventh native rejection, [a skewed merge](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/filters/feMerge/complex-transform.svg),
  reached the filter work limit on PDF export. Its 200 × 200 view box
  produces a 400 × 400 point page. At twice the page resolution the
  skewed surface and the two stages of a linear-light blur put estimated
  work at 74.4 million units, above the 67,108,864 limit.
* The [Ibex manifest](field-regions.json) requests 3072 × 2118 pixels at
  3×. That exceeds both the 2400-pixel edge and 4,194,304-pixel area
  limits. The CLI passed all 17 checks. The two native paths each
  recorded 17 unavailable, giving 492/509 checks across the seven
  smaller sets at 3×. Rerunning just this drawing with automatic sizing
  produced a 2400 × 1656 bitmap and a 202,947-byte PDF with zero
  difference on both backgrounds. The `field-auto` row keeps this result
  separate from the required 3× size.

### Sampling at different replay scales

On the seven smaller sets 323/334 exported pages were below 1% on both
backgrounds at 1×, 334/334 at 2× and 332/333 at 3×. The bitmap and replay
each passed all 509 checks at 1× and 2×. The CLI passed all 509 at every
scale.

The 11 flagged 1× pages all contain filters. Their rasterized groups are
fixed when the page is written. At 1× the bitmap takes samples on a
different grid. For example, the green squares in `feTile/simple-case`
retain their count and placement while the edges soften in replay.
The four strips of `filters-comptran-01-b` retain their colors but differ
along the edges of the bands. Mermaid 12 retains its labels and arrows.
The other cases include shadows, lighting, component transfers, embedded
images and convolution. Only the convolution sample exceeded 1% at 3×.
Review each score in the [data](Replay/scores.tsv) separately from
missing content and failed checks.

### Convolution spacing

[This sample](../../Samples.bundle/filter-feConvolveMatrix.svg) contains
a 5 × 5 blur, sharpening, embossing, a three-pixel shift, a horizontal
wrap and a deliberate coefficient error. For the 300 × 200 drawing,
the page is 600 × 400 points at all three replay scales. By default,
adjacent samples in the bitmap are one pixel apart. The page uses
one point before taking extra samples for antialiasing, as described in
[Filter rendering](../../Documentation/FilterRendering.md#convolution-and-pdf-replay).
At 1×, the lower-left shift therefore covers three pixels in the bitmap
and 1.5 pixels in replay. At 3×, it covers three and 4.5 pixels,
respectively. See the [1× images](Replay/README.md#default-convolution-spacing).

The table gives white and black percentage differences for each
variant. The [single shift](../../Samples.bundle/filter-kernel-spacing.svg)
isolates the distance from the other effects. With `kernelUnitLength="1"`
the two rows align and all shift scores are zero. In the complete sample,
that setting also removes the 3× discrepancy. At 1× the complete sample
still differs by 1.51% on white. The red lower-right cell passed its
[check](filter-regions.json) in every run.

| Artwork and kernel spacing | 1× white / black | 2× white / black | 3× white / black |
|---|---:|---:|---:|
| Full, default | 16.14 / 12.59 | 0 / 0 | 2.85 / 2.50 |
| Full, 0.5 user units | 6.33 / 3.98 | 0 / 0 | 0.02 / 0.01 |
| Full, 1 user unit | 1.51 / 0.55 | 0 / 0 | 0 / 0 |
| Shift, default | 11.72 / 11.80 | 0 / 0 | 4.91 / 6.76 |
| Shift, 1 user unit | 0 / 0 | 0 / 0 | 0 / 0 |

To repeat this test, start with a new directory and the
[native tool](README.md#comparing-native-pdf-output-with-direct-drawing).
Compare the original drawing and the shift test with its explicit
distance removed. The other files supply fixed distances in user units. Review any output at or above 1%.

```sh
folder=.build/kernel-control
mkdir -p "$folder/svg"
cp Samples.bundle/filter-feConvolveMatrix.svg "$folder/svg/full-default.svg"
cp Samples.bundle/filter-kernel-spacing.svg "$folder/svg/shift-one.svg"
sed 's/kernelUnitLength="1" //' "$folder/svg/shift-one.svg" > "$folder/svg/shift-default.svg"
sed 's/<feConvolveMatrix /<feConvolveMatrix kernelUnitLength=".5" /g' \
  "$folder/svg/full-default.svg" > "$folder/svg/full-half.svg"
sed 's/<feConvolveMatrix /<feConvolveMatrix kernelUnitLength="1" /g' \
  "$folder/svg/full-default.svg" > "$folder/svg/full-one.svg"
python3 - "$folder" <<'PY'
import json, sys
from pathlib import Path

folder = Path(sys.argv[1])
check = json.loads(Path("Tools/Corpus/filter-regions.json").read_text())["filter-feConvolveMatrix"]
cases = {path.stem: check for path in (folder / "svg").glob("full-*.svg")}
(folder / "regions.json").write_text(json.dumps(cases, indent=2))
PY
for scale in 1 2 3; do
  "$pdf_tool" --scale "$scale" --out "$folder/pdf-$scale" --regions "$folder/regions.json" "$folder/svg"
done
```

### Fractional morphology follow-up

At `8ba0bbe` only the [fractional erosion](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/filters/feMorphology/fractional-radius.svg)
exceeded 1% among the 1,813 exported resvg pages. The SVG calls for a
green square completely covering a smaller red one. The bitmap showed
no red. At 2× the page showed red in all 1,276 perimeter pixels. Native
difference was 5.41% on white and 6.02% on black.

With radius 10.25, the bitmap rounds 20.5 pixels down to 20. The
oversampled page used 41 internal samples, equivalent to 20.5 pixels at
replay. In a control with the red rectangle removed, alpha at pixel
(140, 300) was 255 in the bitmap and 92 in replay. Even an integral
radius of 10 left alpha 216 there in replay because resampling blended
the edge with transparent neighbours.

The [page-grid fix](../../Documentation/FilterRendering.md#rendering-choices)
at `43030b9` restored alpha 255 in both controls. Replaying the original
drawing left zero visible red pixels. Both difference scores became zero
and the PDF shrank from 35,926 to 13,515 bytes. The [focused measurements](Replay/morphology.tsv)
cover the 17 external morphology cases, `filter-feMorphology.svg` and
`visual/filters.svg`. All 57 direct bitmaps and the 19 CLI images at 2× were
byte-identical across the change. The count below 1% on both backgrounds
rose from 17 to 18 of 19 at 1× and from 18 to 19 at 2×. All 19 stayed
below 1% at 3×. The original integration table retains its earlier scores.

At 3× the sample `filter-feMorphology.svg` changed from zero difference
to 0.40% on white and 0.65% on black. The existing `radius=0.5` gradient
still differs by 7.25% on black at 1×. The half-unit radius rounds down
to zero at that resolution and to one pixel on the 400 × 400 point page.

### Reading the data

[Each row](Replay/scores.tsv) gives the input set, requested scale,
relative SVG name without its extension and CLI status. CLI dimensions
describe the requested bitmap. The next three percentages compare the
CLI with WebKit, the CLI with resvg, then WebKit with resvg. The reference
source is `png` for a sibling image or `cli` for a resvg invocation.
Native dimensions give the requested or capped output. The two PDF
percentages compare replay to the native bitmap over white and black.
`native review` flags rendering errors, missing content, one-sided
transparency, scores at or above 1%, and failed or unavailable bitmap
and PDF checks. A dash means no value or flag applies. The last three
columns give passed checks over expected checks. Classification
uses unrounded percentages.

## Revision e67ff0e

At [e67ff0e](https://github.com/bbdev-codex/SwiftDraw/tree/e67ff0e6aa5f88296076bf068ebebde9870d0414),
**all 1,814 pages SwiftDraw exported from the resvg suite** and
**all 335 pages it exported from the smaller sets** scored below
1% on both backgrounds at 2×. The
[skewed merge](#checking-the-skewed-merge) now exports and
[fractional erosion](#fractional-morphology-follow-up) scores zero.
This rerun used macOS 27.2.1 (26B131), one worker, the [same input
sets](#revision-8ba0bbe) plus the harbor lights sample, and
`--filter-downsampling 4` for both native paths. The factor allows
[smaller filter buffers](../../Documentation/ResourceLimits.md) when
necessary. The work limit stays at 67,108,864 units.

| Native set | Scale | Exported | Below 1% on both | Zero on both | Bitmap checks | Replay checks |
|---|---:|---:|---:|---:|---:|---:|
| Seven smaller sets | 1× | 335/337 | 324/335 | 297/335 | 509/509 | 509/509 |
| Seven smaller sets | 2× | 335/337 | 335/335 | 331/335 | 509/509 | 509/509 |
| Seven smaller sets | 3× | 334/337 | 333/334 | 330/334 | 492/509 | 492/509 |
| [Full resvg](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests) | 2× | 1,814/1,820 | 1,814/1,814 | 1,811/1,814 | 51/51 | 51/51 |

The smaller sets include 17 cases from the full suite. The
[same 11 pages at 1×](#sampling-at-different-replay-scales) and
[default convolution spacing at 3×](#convolution-spacing) still exceed
the threshold. Each of the 2,816 shared native bitmap PNGs matched its
`8ba0bbe` counterpart byte for byte, including the capped Ibex rerun.
All 16 changed replay PNGs contain morphology. The larger of the two
scores for `filter-feMorphology` fell from 0.25% to 0.05% at 1×. At
3× the scores rose from zero to 0.40% on white and 0.65% on black.
No new pages require review.

The [remaining exclusions](#missing-content-and-unavailable-comparisons)
include six external rejections, the malformed sample and the W3C document
with an internal DTD subset. Missing-content warnings persist for four
W3C inputs and 25 resvg inputs. No drawing was blank on just one native
path. The explicit 3072 × 2118 Ibex request at 3× still exceeds both
preview limits. All 17 unavailable checks remain in each denominator.
Automatic sizing gave 2400 × 1656 and zero difference on white and black.

The [native scores](Replay/native-e67ff0e.tsv) pair this run with
`8ba0bbe`. PNG columns compare the saved bytes at each scale. `new`
means the earlier run lacked the image. `field-auto` records the capped
rerun separately. A dash means there was no value or flag. The review
column uses unrounded percentages and includes failed or unavailable
checks.

### Checking the skewed merge

Both the [resvg merge](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/filters/feMerge/complex-transform.svg)
and the [harbor lights](Replay/README.md#harbor-lights) fit on
400 × 400 point pages at the **default** filter setting. The renderer
can drop its optional antialiasing samples while retaining a sample
per page unit. Their PDFs measured 23,426 and 57,572 bytes respectively.
At 1× the merge scored 0.78% on white and 0.97% on black. Its 2× and
3× scores and every harbor lights score were zero.

The [separate controls](README.md#checking-the-filter-work-limit)
passed all 14 region checks per native path at 1×, 2× and 3× with
both the default and factor four. Changing the allowance produced
byte-identical PNGs for each path at each scale. The [measurements](Replay/filter-page-e67ff0e.tsv)
show the percentage of pixels near each target colour at the two
joins. Every other region had 100% coverage.

### Sample comparisons with WebKit and resvg

The [245 sample comparisons](Replay/samples-e67ff0e.tsv) used
[WebKit](https://webkit.org/) 22625.2.8.11.9 with font smoothing off
and the resvg 0.51.0 CLI at 2×. Neither revision supplied an image for
`invalid.svg`. For the 243 rendered samples shared with the `8ba0bbe`
run, all three PNGs per sample matched their earlier versions byte for
byte. The other input sets retain their earlier reference comparisons.

| CLI | Below 1% vs WebKit | Below 1% vs resvg | Below 1% vs either | Region checks |
|---|---:|---:|---:|---:|
| [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0) | 171/244 | 177/244 | 195/244 | 166/257 |
| `e67ff0e` | 205/244 | 191/244 | 228/244 | 257/257 |

The harbor lights sample moved from 3.74% versus WebKit and 2.32%
versus resvg to zero against both. At the lower join 10.49% of the
pixels fell within tolerance of the expected linear RGB mixture in the
new CLI image, up from zero.

At a tolerance of 0.5 percentage points the tool flagged the
[same eight comparisons](Review/README.md) as before. These passed
77/77 region checks, up from 34/77 on 0.31.0. Five moved closer to
WebKit while the text rule scored them
against resvg alone. The remaining three exercise [negative radii](#gradient-templates-and-invalid-radii),
[closed paths](../../Documentation/SVGText.md#text-on-a-closed-path) and
[fitted path text](../../Documentation/SVGText.md#reference-differences-worth-checking).
The sample table preserves every category and the references used
to judge each row.

## Revision 6a6c294

At [6a6c294](https://github.com/bbdev-codex/SwiftDraw/tree/6a6c29476ed9c8ee6eefadbaf4f2577c21aab3d3),
every previously rendered image in the [comparison sets](#revision-e67ff0e)
matched its earlier PNG byte for byte. **Seven drawings now report
missing content** even though their pixels match. Two new controls
demonstrate that SVGs embedded in `feImage` now paint correctly.

The [verification table](Replay/verification-6a6c294.tsv) covers all
seven smaller sets at 1×, 2× and 3×, the [1,820 resvg inputs](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests)
at 2× and the separate capped Ibex replay. Counts include repeated scales
and the smaller selections drawn from the full suite. Release builds ran
serially on macOS 27.2.1 (26B131).

* The CLI reproduced all 2,817 previously available PNGs. The comparison
  used the saved [8ba0bbe images](#revision-8ba0bbe) plus the new harbor
  lights sample at 2× from `e67ff0e`. After checking the SVG inputs and
  the new CLI PNGs, we reused the earlier WebKit and resvg comparisons.
  Neither reference engine ran again. Two additional harbor lights
  renders at 1× and 3× used its 150 × 150 browser viewport. The CLI
  passed 1,602/1,602 checks, including these extra scales.
* With `--filter-downsampling 4`, both images of each of 2,819 native
  pairs matched their `e67ff0e` counterparts. All PDF byte counts, scores
  and region measurements were unchanged. At 2× all 335 exported pages
  in the smaller sets and all 1,814 in the full suite scored below 1%
  on both backgrounds. Each native path passed 1,561/1,578 checks.
  The other 17 remain unavailable at the requested 3× Ibex size.
  All 12 [page filter
  controls](#checking-the-skewed-merge) also retained their images and
  measurements at both settings. The [stress check](README.md#large-and-malformed-inputs)
  rendered six valid inputs and rejected all five invalid or excessive ones.

For each SHA-256 column, sort the files by relative path. For each file
write the lowercase SHA-256 of its bytes, two spaces, the path including
its extension and a newline. Hash the resulting UTF-8 text. Reference
paths start with `webkit/` or `resvg/`. Other paths are relative to the
input or renderer folder. A dash denotes an absent set.

### New missing-content reports

[reference-local-only.svg](../../Samples.bundle/reference-local-only.svg)
uses both a local shape and `other-document.svg#shape`. The second
reference now triggers `.missingContent` at all three scales.
Four [W3C](https://www.w3.org/Graphics/SVG/Test/Overview.html) reports
persist. The full resvg set increased from 25 to 31. All six additions
come from [structure/use](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests/tests/structure/use).

* `xlink-to-an-external-file` names another document. The three
  `xlink-to-an-invalid-element` cases target a gradient stop, an
  unknown element and a linear gradient.
* `nested-recursive-1` tries to use a second `use` declared inside
  the first. `nested-recursive-2` references its own outermost `svg`.
  Neither target is in the drawable element index. A reader that
  rejects incomplete drawings will decline both. The controls below
  distinguish a root reference from a valid nested viewport.

### Diagnostic controls

The [26 controls](README.md#checking-reference-and-label-diagnostics)
compare `e67ff0e` and `6a6c294` at 2×. The CLI, bitmap and PDF each
improved from **129/133 to 133/133** region checks. The
[per-file results](Replay/controls-6a6c294.tsv) list the missing-content
flag, full transparency, check counts and PNG changes.

* The two [embedded filter SVGs](../../SwiftDraw/Tests/EmbeddedSVGTests.swift)
  previously produced fully transparent images on both native paths.
  The child sets its own blue fill despite the parent's red style.
  The `meet` case fills the central 40 × 40 square. With
  `preserveAspectRatio="none"` it fills the entire 80 × 40 subregion.
  A malformed child still paints nothing and now reports missing content.
* Hidden, unused and unselected text references no longer trigger
  `.missingContent`. A visible missing label still does. Missing and external
  `use` targets now report the omission. Local aliases, forward
  references, symbols, escaped fragments, XLink, nested SVG viewports
  and targets inside hidden containers all retain the blue mark
  without a missing-content report.
* A reference to the outermost `svg` reproduces the new diagnostic.
  Self-references, a pair of mutually recursive uses and references to
  an enclosing group or nested SVG terminate without a diagnostic. Each
  leaves the adjacent blue mark intact.

## Revision 9dc19d8

[9dc19d8](https://github.com/bbdev-codex/SwiftDraw/tree/9dc19d85963e696f34512c60532c023bc65afa51)
restores visible words inside hidden text. **All 2,819 existing CLI
images, 2,819 native bitmaps and 2,819 PDF replays** matched their
[6a6c294](#revision-6a6c294) counterparts byte for byte. Three existing
drawings gained a missing-content diagnostic. Existing page sizes, PDF
byte counts, scores and candidate region measurements stayed the same.

The [verification table](Replay/verification-9dc19d8.tsv) includes the
new [visibility sample](../../Samples.bundle/text-visibility.svg).
Release builds ran serially on macOS 27.2.1 (26B131) with
`--filter-downsampling 4` for the native paths. Counts include the
overlap between the smaller sets and the 1,820 resvg files.

| Set | Scale | CLI PNGs | CLI checks | PDF exports | Below 1% on both mattes | Checks per native path |
|---|---:|---:|---:|---:|---:|---:|
| Seven smaller sets | 1× | 336/338 | 545/545 | 336/338 | 325/336 | 537/537 |
| Seven smaller sets | 2× | 336/338 | 545/545 | 336/338 | 336/336 | 537/537 |
| Seven smaller sets | 3× | 336/338 | 545/545 | 335/338 | 334/335 | 520/537 |
| [Full resvg](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests) | 2× | 1,814/1,820 | 51/51 | 1,814/1,820 | 1,814/1,814 | 51/51 |
| Ibex with automatic sizing | 3× | — | — | 1/1 | 1/1 | — |

The oversized 3× Ibex request still fails explicitly. The separate
2,400 × 1,656 replay leaves its 17 original checks unavailable. In all,
the CLI passed 1,686/1,686 checks and each native path passed
1,645/1,662. The [same scaled filter pages](#sampling-at-different-replay-scales)
remain above threshold. All 12 [page budget cases](README.md#checking-the-filter-work-limit)
matched their earlier images and measurements at factors 1 and 4.
The [stress run](README.md#large-and-malformed-inputs) rendered six
valid files and rejected five invalid or excessive inputs.

Only matching SVG, candidate and reference PNG hashes qualified for
reuse. The verification table uses the [earlier hash format](#revision-6a6c294)
and includes reference hashes for successful CLI outputs. WebKit had
no reference for `structure/systemLanguage/on-svg` and resvg had none
for `structure/svg/not-UTF-8-encoding`. We rendered the visibility and
harbor lights samples afresh at all scales using WebKit 22625.2.8.11.9
and resvg 0.51.0 with font smoothing off. Harbor lights scored below
1% against both engines at every scale.

### Sample comparison with 0.31.0 at 2×

A separate `swiftdraw-diff compare --base 0.31.0 --jobs 1 --resvg`
run used all 246 samples at `9dc19d8`. The [245 earlier rows](Replay/samples-e67ff0e.tsv)
were unchanged, including the rejection of `invalid.svg`. For the added
sample the upstream PNG was byte-identical to the earlier renderer
in the [visibility checks](Replay/visibility-9dc19d8.tsv).

| Revision | Below 1% vs WebKit | Below 1% vs resvg | Below 1% vs either | Region checks |
|---|---:|---:|---:|---:|
| 0.31.0 | 171/245 | 177/245 | 195/245 | 174/285 |
| `9dc19d8` | 206/245 | 192/245 | 229/245 | 285/285 |

The comparator classified 184 as unchanged, 34 as improved, 11 as mixed,
nine as changed and eight as regressed. It exited with status 1. Those
[eight flagged differences](Review/README.md) remained unchanged and
passed 77/77 independent region checks. Inspect those examples when
choosing text fitting, bidirectional layout or paint behavior. A smaller
pixel difference can coincide with missing content or different fonts.

### Restoring visible text

The [visibility checks](README.md#checking-visible-text-inside-hidden-groups)
test each letter in four aligned words, plus the clear regions on each
side. Each SwiftDraw path improved from **8/28 to 28/28** at every scale.
The earlier renderer left all four words blank. Both releases scored
zero difference between the native bitmap and replay, so that comparison
alone would have missed the omission.

The second column of the [drawing](../../Samples.bundle/text-visibility.svg)
should have four aligned words. The last line hides the prefix by opacity.
These captures use the project sample and are covered by the project license.

| 0.31.0 | `9dc19d8` |
|---|---|
| ![All four words missing](Review/base/text-visibility.png) | ![All four words aligned](Review/head/text-visibility.png) |
| **WebKit** | **resvg** |
| ![Four aligned words](Review/webkit/text-visibility.png) | ![Four words, extra XX prefix on the last line](Review/resvg/text-visibility.png) |

| CLI difference on `text-visibility` | 1× | 2× | 3× |
|---|---:|---:|---:|
| Earlier vs WebKit | 5.68% | 5.25% | 5.12% |
| Current vs WebKit | 0.01% | 0.26% | 0.00% |
| Earlier vs resvg | 6.27% | 5.80% | 5.61% |
| Current vs resvg | 0.56% | 0.52% | 0.50% |

WebKit passed all 28 checks. At each scale resvg passed 27 and painted
`XX` inside the zero-opacity prefix on the last row. The
[paired scores](Replay/visibility-9dc19d8.tsv) also cover nine
self-contained controls at 2×. The two reference runs for each input
and scale produced identical PNGs per engine. In `visibility-clip`
SwiftDraw and resvg paint the blue letters through a text clip, while
WebKit leaves a blank image. In `visibility-zero-opacity` SwiftDraw
and WebKit leave the area clear while resvg paints the letters.
Both independent engines save images on white. Their control counts
therefore include failed black-background checks even where the
visible content agrees. SwiftDraw keeps transparency on all three paths.

### Filter images and missing labels

The full resvg set increased from 31 to 34 reports. All additions
come from [filters/feImage](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests/tests/filters/feImage).
`simple-case` and `svg` name external files. `link-to-an-invalid-element`
references a rectangle without width or height. The [filter policy](../../Documentation/FilterRendering.md)
leaves the unavailable primitive transparent and reports the omission.

The [47 controls](Replay/controls-9dc19d8.tsv) combine the 26 earlier
drawings with [21 new ones](README.md#checking-active-filter-images-and-text-references).
Each SwiftDraw path improved from **193/201 to 201/201**. Four restored
words account for the eight additional checks across CSS, nested spans,
path text and clipping. Six other controls gained a diagnostic without
changing pixels. Four involve an external image, a missing fragment,
an invalid rectangle or a gradient used as an image. Two require a
missing text reference or path inside a hidden parent. Malformed image
data still triggers a report. Valid local images, empty or unused
primitives, cycles and fully suppressed text avoid false reports.

## Revision 15967f1

[15967f1](https://github.com/bbdev-codex/SwiftDraw/tree/15967f1795add9a45291ea22bbeae2df154abb9e)
checks [decoded raster rows](../../Documentation/ResourceLimits.md)
before accepting an image. Repeating the [9dc19d8 comparison](#revision-9dc19d8)
reproduced all hashes across 23 groups. Each of the three
paths matched all 2,822 previous PNGs byte for byte. All PDF byte counts
(118,229,900 bytes in total), scores, diagnostics and rejections matched.
The 47 diagnostic and 12 page budget controls also stayed unchanged.
Repeating the complete `swiftdraw-diff compare --base 0.31.0 --jobs 1 --resvg`
run produced identical results for all 246 sample rows, including the
[eight reviewed differences](Review/README.md). The comparison again
exited with status 1. See [the performance measurements](../Benchmark/RESULTS.md)
for the cost of parsing and drawing the embedded image.

The 44 distinct SVGs with embedded raster images carry 24 unique
PNG, JPEG, GIF, WebP and AVIF payloads. Across scales and repeated
sets they produced 71 pages with no missing content. Poppler
`pdfimages` 26.07.0 extracted 195 portable bitmaps from these pages.
Each matched its earlier counterpart byte for byte.

The [12 new controls](raster-controls.py) pair the same 16 × 16 test
PNG with a copy whose first `IDAT` data byte is zero. Previously, the
unreadable image left the bitmap clear but painted solid blue tiles
in PDF replay for repeated images, `use` and a nested SVG. In all three
cases the replay now stays transparent. The difference on white and
black fell from 99.65% to zero. At 2× the [PDF checks](Replay/raster-15967f1.tsv)
improved from **90/102 to 102/102**. The CLI and bitmap passed all
102 on both revisions.
The four active damaged cases, including `feImage`, now report missing
content. Hidden and unused images stay silent.

## Revision c156ca7

[c156ca7](https://github.com/bbdev-codex/SwiftDraw/tree/c156ca7e852f3f8a9d47ac5209b59709b6c658d4)
improved font selection from **7/14 to 14/14** on each SwiftDraw path at
1×, 2× and 3×. Both versions passed all 114 ink and margin checks per
path and scale. The [five reference labels](README.md#checking-font-families)
revealed the wrong typefaces. These runs used macOS 27.2.1 (26B131).
They do not exercise the iOS font lookup path.

The [font table](Replay/font-matches-c156ca7.tsv) lists each label's
byte-identical matches within one engine. The SwiftDraw results agree
across the CLI, native drawing and PDF replay at every scale. Seven
labels changed. These cover local and embedded aliases, case folding
with `ß` or accents, a decomposed name and the distinction between
quoted and unquoted `serif`. The [family tests](../../SwiftDraw/Tests/LayerTree/LayerTree.FontCascadeTests.swift)
cover Unicode folding without normalization.

At 2× WebKit matched 12/14 variants. Its `RÉSUMÉ` and `STRASSE`
outputs matched Helvetica. The declared families `Résumé` and `Straße`
use the embedded Silkscreen font.
In resvg, the local, embedded and plain reference PNGs were identical.
A plus sign joins indistinguishable references in the table.

A public parser probe used `.untrusted` limits with `maxWork` set to
8,192. Twelve one-letter labels inherited Courier successfully. The
same group inheriting eight named families, or one label with an
8,192-byte family name, raised `SVG.LimitError` for `.work`. At 65,536
all parsed. At 4,096 even the twelve-label Courier group hit the limit.
These measurements include XML parsing and layer construction.

Across the 23 existing groups, all 2,822 PNGs per path matched
[15967f1](#revision-15967f1) byte for byte. PDF byte counts, scores,
missing-content reports and rejections were unchanged. The main 3×
Ibex request still exceeds the preview limits and leaves 17 checks
unavailable on each native path. A [separate check](README.md#checking-the-fitted-ibex-drawing) mapped the original
regions onto the 2,400 × 1,656 fitted images. [All 17 checks](Replay/ibex-auto-fit.tsv)
passed on both paths and all measured percentages matched between
`15967f1` and `c156ca7`. The separate checks leave the original totals
unchanged.

## Revision a62413b

[a62413b](https://github.com/bbdev-codex/SwiftDraw/tree/a62413bc67ce295646f326f617fca78c7572e7ed)
passed **37/37** [composition checks](README.md#checking-composition-and-hidden-geometry),
up from **29/37** on `c156ca7`. The counts below apply to the CLI, direct
bitmap and replay at each of 1×, 2× and 3×. Two false missing-content
reports also cleared. The [paired measurements](Replay/compositing-a62413b.tsv)
use the same five files and checks on both revisions.

| Sample | `c156ca7` | `a62413b` | Observation |
|---|---:|---:|---|
| Overlapping clips | 8/12 | 12/12 | Both halves of the alpha bar and the linear-light lower bar recovered. |
| Embedded SVGs | 5/7 | 7/7 | The isolated blue square and the green color-dodge result match their swatches. |
| Local images | 6/8 | 8/8 | Both dots appeared. Inactive references stopped producing a warning. |
| Root background | 3/3 | 3/3 | Both revisions produced a blue left half and a clear right half. |
| Transparent reference | 7/7 | 7/7 | The bar retained its 80-unit width. The hidden group stopped producing a warning. |

At 2× the earlier mask image differed from WebKit by 72.65% and
from resvg by 72.66%. Both scores fell to zero. Within SwiftDraw,
the only scored replay difference in these five samples was at 1× on
the mask drawing. Six pixels on white (0.03532%) and two on black
(0.01185%) were confined to two 2 × 2 pixel areas at the top left
and bottom left corners of the opaque bar. The overlap passed all checks.

### Independent references for the five samples

WebKit and resvg save opaque images on white. The table retains all
37 checks and also gives separate counts for the 26 that use white.
WebKit passed 18/26 and resvg passed 25/26 at each scale.

* The [root filter](../../Samples.bundle/filter-root-background.svg)
  tests SwiftDraw’s treatment of the CSS background as input to the
  filter. WebKit fills the entire viewport red. The resvg image is
  blank. SwiftDraw differs from both by 100%.
* WebKit leaves the [two dots](../../Samples.bundle/filter-local-image.svg)
  blank, matching the earlier omission. SwiftDraw now agrees with
  resvg on this drawing at all three scales.
* WebKit multiplies the [first embedded image](../../Samples.bundle/image-embedded-blends.svg)
  against the yellow parent and paints it green. SwiftDraw and resvg
  keep this square blue. Only the second image has a multiply blend
  on the outer element.
* For [transparent references](../../Samples.bundle/transparent-reference.svg)
  WebKit draws the correct shape in `#1662a3`. Three checks require
  `#1462a3` within one level per channel. The whole-image comparison
  scores zero despite that small red-channel difference.

### Repeat comparison

The [23 groups](Replay/verification-a62413b.tsv) cover 251 samples
plus the core, W3C, field, review, selected and stress sets at 1×,
2× and 3×. They include all 1,820 resvg tests at 2×. On macOS
27.2.1 (26B131) each path reproduced all 2,822 prior PNGs byte for
byte. The original PDF byte counts, 49 missing-content reports,
scores and rejections were unchanged. SHA-256 checks confirmed the
SVG files and 5,642 archived reference PNGs before reuse. The five
additions used 30 fresh offline images from WebKit 22625.2.8.11.9
and resvg 0.51.0.

* The CLI rendered 2,837 of 2,849 inputs and passed **1,797/1,797**
  region checks.
* With `--filter-downsampling 4`, 2,825 of 2,837 native pairs scored
  below 1% on both backgrounds, including all 2,155 at 2×. The 2,850
  attempts include a separate fitted Ibex run. The bitmap and replay
  each passed **1,756/1,773** checks. The original 3× Ibex viewport
  still exceeds the preview limit and leaves 17 checks unavailable.
  The [fitted comparison](Replay/ibex-auto-fit.tsv) passed 17/17 again
  on each path with identical measurements.
* All 47 diagnostic, 12 page budget, 12 raster and 19 font controls
  retained their results. All 195 images extracted from the 71
  raster-bearing pages still matched the previous decoded bytes.

## Revision c94a862

[c94a862](https://github.com/bbdev-codex/SwiftDraw/tree/c94a8622478cae95fa14fc007a57ad7cd29f8820)
passed **52/52** [viewport checks](README.md#checking-nested-and-inactive-viewports),
up from **41/52** on `a62413b`. The [paired measurements](Replay/viewport-c94a862.tsv)
use the same three samples for both releases. Each count applies to the
CLI, direct bitmap and PDF replay at 1×, 2× and 3×.

| Sample | `a62413b` | `c94a862` | What changed |
|---|---:|---:|---|
| [Nested SVGs](../../Samples.bundle/viewport-containers.svg) | 20/28 | 28/28 | All four bars now align with their swatches and clip at the viewport edges. |
| [Paint resources](../../Samples.bundle/viewport-inactive-paint.svg) | 10/12 | 12/12 | An uninstantiated symbol in a switch no longer produces a red square. |
| [Instance dimensions](../../Samples.bundle/viewport-instances.svg) | 11/12 | 12/12 | The zero-height switch child no longer obscures part of the first blue square. |

The paint and instance samples also lost their false missing-content
reports. Both versions scored zero difference between direct drawing
and replay on all three samples, even where both paths missed the same
checks. At 2× the new nested SVG drawing scored zero against WebKit
and resvg, down from 87.72% and 88.11% respectively. The paint sample
went from 19.88% against both to zero.

### Zero-sized instances

All three engines draw the four active blue squares. Only SwiftDraw
keeps the entire lower row clear. WebKit also paints two red squares
for the zero-width symbol instance and zero-height SVG instance.
[SVG 2 on `use`](https://www.w3.org/TR/SVG2/struct.html#UseElement)
disables rendering in those two cases. The same dimensions on a
reference to a regular group leave that group visible.

The resvg output adds two more red squares where a nested SVG has
zero width or zero height. [SVG 1.1 on `svg` dimensions](https://www.w3.org/TR/SVG11/struct.html#SVGElementWidthAttribute)
explicitly suppresses such elements. [SVG 2 on zero-sized viewports](https://www.w3.org/TR/SVG2/coords.html#ViewBoxAttribute)
notes the same convention when discussing the viewBox. The final [switch](https://www.w3.org/TR/SVG2/struct.html#SwitchElement)
selects its first eligible child even when that child paints nothing.

At 2× the difference from WebKit fell from 43.08% to 33.14% and the
difference from resvg fell from 55.94% to 49.70%. The paired table
includes all 52 checks and a separate count for the 34 on white.
Both reference engines save opaque white backgrounds. On white,
WebKit passed 32/34 and resvg passed 30/34 at all three scales.

### Corpus totals

The [23 groups](Replay/verification-c94a862.tsv) repeat the
[previous comparison](#revision-a62413b) with 254 samples. The CLI,
native drawing and replay each reproduced all 2,837 prior PNGs byte
for byte. The original PDF byte counts, scores, 49 missing-content
reports and rejections were unchanged. Source and reference hashes
matched before reuse of 5,672 archived PNGs. The new samples used 18
fresh offline images from WebKit and resvg.

* The CLI rendered 2,846 of 2,858 inputs and passed **1,953/1,953** checks.
* With `--filter-downsampling 4`, 2,834 of 2,846 native pairs scored
  below 1% on both backgrounds, including all 2,158 at 2×. The 2,859
  attempts include the fitted Ibex drawing. The bitmap and replay each
  passed **1,912/1,929** checks. The original 3× Ibex request still
  exceeds the preview limit. All 17 unavailable checks passed on the
  [separate fitted export](Replay/ibex-auto-fit.tsv).
* All 47 diagnostic, 12 page budget, 12 raster and 19 font controls
  retained their earlier results. All 195 images extracted from the
  71 raster-bearing pages reproduced the earlier decoded bytes.

## Revision 208f0d4

[208f0d4](https://github.com/bbdev-codex/SwiftDraw/tree/208f0d4c7e43de869ae7df0f02c21f1ffded18d0)
passed **83/83** [label and dash checks](README.md#checking-labels-and-dash-declarations),
up from **49/83** on `c94a862`. The [paired measurements](Replay/label-dash-208f0d4.tsv)
use the same two files on both revisions. Each count applies to the CLI,
direct bitmap and PDF replay at 1×, 2× and 3×.

### Dash panel

Using the [sample comparison workflow](Review/README.md#how-to-reproduce-this-comparison)
at 2×, the tool counted **38,388 changed pixels** between SwiftDraw
0.31.0 and `208f0d4` in this 320 × 160 image. The baseline PNG is
byte-identical to the `c94a862` capture. Each image links to its original.

| SwiftDraw 0.31.0 | SwiftDraw `208f0d4` |
|---|---|
| [![Three dash rows and a narrow strip on the left](Review/base/dash-declarations.png)](Review/base/dash-declarations.png) | [![Three dash rows on the restored pale panel](Review/head/dash-declarations.png)](Review/head/dash-declarations.png) |
| **WebKit** | **resvg** |
| [![Teal dashes on a pale panel](Review/webkit/dash-declarations.png)](Review/webkit/dash-declarations.png) | [![Teal dashes on a black panel](Review/resvg/dash-declarations.png)](Review/resvg/dash-declarations.png) |

The [panel](../../Samples.bundle/dash-declarations.svg) improved from
**37/71 to 71/71**. The earlier parser treated `width:4` inside a quoted
custom property as a separate declaration. Only a four-unit strip
remained. All 33 dashes were present, but the 30 gaps and four panel
margins were missing their pale background.

Both revisions scored **0% difference from WebKit** at every scale.
The largest channel difference between `#e0f4f2` and white is 31.
The [comparison tool](../swiftdraw-diff/Sources/SwiftDrawDiffCore/Diff.swift)
counts a pixel when a channel differs by more than 32 after blurring.
The region checks use a tolerance of two on the fill.

A scan across the middle row and down the left margin measured the
repaired panel at **152 × 72** units, starting at (4, 4). Across all
three paths and scales, each row started at x = 16 and contained eleven
eight-unit dashes separated by four-unit gaps. WebKit matched the pale
panel. The resvg output had a black panel with the same dash positions.
At 2× that color difference produced a 96.34% score against SwiftDraw.
Of the 69 checks on white, WebKit passed 69 and resvg passed 35.
Both reference images are opaque, so the two black-background checks
also fail on those images.

### Transparent alternate labels

The [status label](../../Samples.bundle/transparent-labels.svg) passed all
12 checks in both revisions. All nine SwiftDraw PNGs matched their earlier
counterparts byte for byte. The change corrected a false missing-content
report for the hidden group. The [2× controls](README.md#checking-labels-and-dash-declarations)
changed only the group opacity. Both native paths retained the visible
checkmark and **Ready** label in all three cases.

| Group opacity | `c94a862` reports missing content | `208f0d4` reports missing content |
|---|---|---|
| 0 | Yes | No |
| 0.001 | Yes | Yes |
| 1 | Yes | Yes |

### Repeat comparison of all groups

The [23 groups](Replay/verification-208f0d4.tsv) repeat the
[previous comparison](#revision-c94a862) with 256 samples. All 2,846
prior PNGs per path matched byte for byte. The earlier PDF byte counts,
scores, 49 missing-content reports and rejections were unchanged. The
comparison verified source and image hashes before reusing 5,690
reference PNGs. WebKit and resvg rendered 12 fresh images of the additions.

* The CLI rendered 2,852 of 2,864 inputs and passed **2,202/2,202** checks.
* With `--filter-downsampling 4`, the native run produced 2,852 pairs
  from 2,865 attempts, including the fitted Ibex drawing. Of those pairs,
  2,840 scored below 1% on both backgrounds, including all 2,160 at 2×.
  Each path passed **2,161/2,178** checks. All 17 checks unavailable on
  the oversized 3× Ibex request passed on the [separate fitted
  export](Replay/ibex-auto-fit.tsv).
* The 47 diagnostic, 12 page budget, 12 raster and 19 font controls kept
  their previous results. All 195 images extracted from 71 raster-bearing
  pages reproduced the earlier decoded bytes.

## Revision b39a85e

[b39a85e](https://github.com/bbdev-codex/SwiftDraw/tree/b39a85e7f0badd3f546a2acc6928f5e666875edc)
removed the seams between the [heart](../../Samples.bundle/crisp-heart.svg)
cells. The CLI, native bitmap and native PDF replay each went from **12/21**
to **21/21** on the [same checks](README.md#checking-the-pixel-heart) at
1×, 2×, 3× and two fitted sizes. Each pixel was opaque coral or navy.
Both reference engines passed all 21 checks at all three integer scales.
See the [paired scores](Replay/heart-b39a85e.tsv).

| PDF replay at 2× on `208f0d4` | PDF replay at 2× on `b39a85e` |
|---|---|
| [![Earlier heart with seams between cells](Replay/before/crisp-heart.png)](Replay/before/crisp-heart.png) | [![Current heart with solid cells](Replay/pdf/crisp-heart.png)](Replay/pdf/crisp-heart.png) |

### Replaying one heart page

Reopening the same 192 × 176 point PDF from `b39a85e` with default Core
Graphics antialiasing restored the seams. Turning antialiasing off for
that page restored the solid color. The [pixel counts](Replay/heart-playback-b39a85e.tsv)
matched the earlier and current builds respectively across all three
SwiftDraw paths.

| Bitmap | Pixels outside the palette by default | With the playback hint |
|---|---:|---:|
| 60 × 55 | 552 | 0 |
| 96 × 88 | 670 | 0 |
| 132 × 121 | 1,269 | 0 |
| 192 × 176 | 962 | 0 |
| 288 × 264 | 2,052 | 0 |

All three current paths agreed pixel for pixel at every size. Each pixel
that overlapped any part of a cell was coral, including every interior
join. This can extend the outline beyond a pixel-center rule. At 60 × 55,
105 coral pixels had centers outside the shape. Apply the [playback hint](../../Documentation/NativeRendering.md#pixel-art-and-pdf-playback)
when opening an all-crisp page. A standalone PDF cannot request it.

### Differences at half-pixel edges

The [2× comparisons](Replay/thresholds-b39a85e.tsv) against `0.31.0` use
the 257 samples with both [channel thresholds](README.md#checking-pale-fills).
At the default 32 the heart and [effigy](../../Samples.bundle/effigy.svg)
both scored as regressions against resvg. At 8 both scored as
improvements. Of the previous 256 samples, only the effigy changed
at either threshold.

| Threshold | Unchanged | Improved | Mixed | Changed within tolerance | Regressed |
|---|---:|---:|---:|---:|---:|
| 32 | 186 | 38 | 12 | 10 | 11 |
| 8 | 186 | 41 | 12 | 9 | 9 |

SwiftDraw matched WebKit **exactly** on both images. The following
counts use unblurred RGBA pixels.

| Drawing and bitmap | Changed from `0.31.0` | Different from WebKit | Different from resvg |
|---|---:|---:|---:|
| Heart, 192 × 176 | 962 | 0 | 184 |
| Effigy, 300 × 300 | 1,866 | 0 | 562 |

Every differing pixel lay on a cell edge at a half-pixel position.
With zero-based indices, either coordinate was in {21, 54, 87, 120, 153}
for the heart or {37, 112, 187, 262} for the effigy. The CLI comparison
fits the effigy to 150 × 150 before scaling. Native rendering uses its
32 × 32 viewBox and places every edge on an integer at 2×. Both 64 × 64
native images were unchanged.

### Mixed pages

The [circle](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/painting/shape-rendering/crispEdges-on-circle.svg)
has a crisp green disk inside an ordinary black frame. Direct drawing
now hardens the circle edge. Replay retains default smoothing across
this mixed page. All 1,204 changed native bitmap pixels at 400 × 400 and
all 940 changed CLI pixels at 300 × 300 were within 0.68 pixels of the
circle outline. The native replay difference rose from zero to **1.96242%**
on white and **0.00964%** on black. The CLI difference rose from zero
to 3.75601% against WebKit and 3.28839% against resvg.

The [four-line comparison](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/painting/shape-rendering/on-horizontal-line.svg)
changed only on its `crispEdges` line. The [platform badge](Fixtures/badges/platform.svg)
changed only at the join between its rectangles. The single column at
x = 87 times the scale became opaque `#6343a8`, matching both references.

### Corpus totals at b39a85e

The [23 groups](Replay/verification-b39a85e.tsv) repeat the
[previous comparison](#revision-208f0d4). All 2,852 earlier PDF replay
PNGs matched byte for byte, as did 2,847 direct bitmaps and 2,844 CLI
PNGs. Earlier PDF byte counts, the 49 missing-content reports and all
rejections were unchanged. The run verified the hashes of inputs and
5,702 archived reference PNGs. WebKit and resvg rendered six new heart
references.

* The CLI rendered 2,855 of 2,867 inputs and passed **2,265/2,265** checks.
* With `--filter-downsampling 4` the native run produced 2,855 pairs
  from 2,868 attempts. Of these, 2,842 scored below 1% on both backgrounds.
  The circle was the only exception at 2×, where 2,160 of 2,161 pairs
  passed that threshold. Each path passed **2,224/2,241** checks. The
  3× Ibex request exceeded the size limit, leaving 17 checks unmet.
  All 17 passed on the [separate fitted export](Replay/ibex-auto-fit.tsv).
* The 47 diagnostic, 12 page budget, 12 raster and 19 font controls kept
  their previous results. All 195 images extracted from 71 raster-bearing
  pages matched the earlier decoded bytes.

## Revision 9a946cb

[9a946cb](https://github.com/bbdev-codex/SwiftDraw/tree/9a946cb0c491c4c994f810f83a7bd811436aca44)
kept the [heart](#revision-b39a85e) solid and restored smoothing on
curves, sloping edges and translucent fills. In the [geometry control](README.md#checking-curves-and-translucent-cells)
the `crispEdges` row now matches the `auto` row pixel for pixel in the
CLI and direct bitmaps. The lower row never changed.
The table counts differing pixels between the two rows of each image.
Areas are in square SVG units on `9a946cb`.

| Scale | CLI or direct, `b39a85e` | CLI or direct, `9a946cb` | PDF, both | Circle area | Stroke area |
|---|---:|---:|---:|---:|---:|
| 1× | 274 | 0 | 0 | 281.932 | 24.489 |
| 2× | 542 | 0 | 12 | 283.277 | 24.344 |
| 3× | 864 | 0 | 0 | 283.220 | 24.331 |

At 1× the upper circle and diagonal previously covered 324 and 20
square units in direct drawing, without any partial pixels. Their
geometric areas are 283.529 and 24.270. All three current outputs had
60 partial pixels on the circle and 57 on the diagonal at 1×. At every
scale the diagonal formed a single connected stroke. All four solid
marks passed the area checks. The interior colors also passed, including
the three translucent cells.

Each PDF had one 240 × 96 point page. The exact row check still flags
**12 pixels at 2×** along the rotated square. The largest channel
difference was 2 out of 255. The page coordinates show small rounding
differences. One pair of corresponding corners had y coordinates of
51.40165 and 3.401646 points, a separation of 48.000004 points. The
decoded drawing instructions and all three replay PNGs matched across
revisions. At the default threshold the new sample scored zero
difference between direct drawing and PDF replay on both backgrounds.

### Corpus totals at 9a946cb

Across [23 groups](Replay/verification-9a946cb.tsv), the [green circle](#mixed-pages)
was the only previous drawing with changed CLI or direct PNGs. Both
matched `208f0d4` again. Its PDF and reference comparison scores returned
to zero. The platform badge kept its opaque join. All 2,855 previous PDF
replay PNGs matched byte for byte. The previous PDF sizes, 49 missing-content
reports and rejection sets were unchanged. The run verified 5,708 archived
reference PNGs and added six WebKit and resvg renders.

* The CLI rendered 2,858 of 2,870 inputs and passed **2,265/2,265** checks.
* Native drawing with `--filter-downsampling 4` produced 2,858 pairs in
  2,871 attempts. Of these, 2,846 scored below 1% on both backgrounds,
  including **2,162/2,162** at 2×. Both paths passed **2,224/2,241**
  checks. The 3× Ibex request exceeded the size limit. All 17 unmet
  checks passed on the [separate fitted export](Replay/ibex-auto-fit.tsv).
* The 47 diagnostic, 12 page budget, 12 raster and 19 font controls kept
  their previous results, as did the 195 images extracted from 71 pages.

## Revision aa55743

[aa55743](https://github.com/bbdev-codex/SwiftDraw/tree/aa5574311694b209c2ea4da32e3c7d957efa6c4c)
restored the half-pixel seams in [opacity-cells.svg](../../Samples.bundle/opacity-cells.svg).
The [alpha check](README.md#checking-opacity-at-fractional-edges) compared
every pixel before compositing. CLI and direct drawing passed in both
versions. PDF replay now matches both. The earlier replay lost opacity
at x = 11.5, even though the default comparison scored zero difference.

| Scale | Earlier PDF seam alpha | Current PDF seam alpha | Current pixels at 112 | Current pixels at 128 |
|---|---:|---:|---:|---:|
| 1× | 60 | 112 | 48 | 1,680 |
| 2× | 128 | 128 | 0 | 6,912 |
| 3× | 60 | 112 | 144 | 15,408 |

The seam at x = 35.5 used `fill-opacity` and kept the expected alpha
throughout. The overlapping group stayed at 128. Each 144 × 48 point
page went from three Form XObjects to one and from 6,409 to 5,598 bytes.

### Changes to earlier drawings

Of 2,858 earlier outputs per path, 48 CLI PNGs, 33 direct PNGs and 41
replay PNGs changed. The largest change in any RGB channel over white
or black was 4 out of 255 in the CLI and direct drawings and 31 in PDF
replay. For each changed native pair, summing absolute RGB differences
between the direct bitmap and replay on both backgrounds gave 36 smaller
errors, one tie and four increases.

* [stylesheet-ring](../../Samples.bundle/stylesheet-ring.svg) dropped from
  36 forms to zero. Replay now matches direct drawing exactly, down from
  497, 72 and 1,374 differing pixels at 1×, 2× and 3×. Both
  `painting/marker/orient=1.5rad` and `orient=9999` lost their 70 mismatches
  at 2×. These markers had the largest channel changes.
* In the two `painting/marker/target-with-subpaths` tests at 2×, exact
  native matches became differences of at most 2 levels per channel.
  The other two increases, on `filter-feConvolveMatrix` and
  `gradient-alpha-overlay` at 2×, added 9 and 2 levels respectively
  across all pixels and channels combined.
* Only the [convolution sample](#convolution-spacing) changed native
  scores. At 1× the white score went from 16.14% to 16.10% and black
  from 12.59% to 12.66%. At 3× they fell from 2.85% and 2.50% to 2.75%
  and 2.49%. Setting `kernelUnitLength="1"` restored both 3× scores to
  zero. Of five changed CLI comparisons against independent references,
  four improved. At 3× `filter-feMorphology` went from 0.90583% to
  0.90769% against WebKit.

To isolate the opacity change, replace `opacity` with `fill-opacity` on
individual solid shapes, including the stylesheet for the ring. Keep
gradients and group opacity intact. At all three scales, the check covered
`stylesheet-ring`, `gradient-alpha-overlay`, `recursive-references`,
`filter-feConvolveMatrix`, `filter-feMorphology`, the W3C test
`masking-opacity-01-b` and the resvg case `painting/marker/on-ArcTo`. The resvg
`filters/filter/content-outside-the-canvas-2` and
`structure/use/opacity-inheritance` cases were checked at 2×. All 46
current native PNGs matched these controls byte for byte. The 2×
`opacity-inheritance` center stayed at alpha 64 in all three paths,
consistent with applying half-opacity twice.

### Corpus totals at aa55743

The [23 groups](Replay/verification-aa55743.tsv) include 259 samples.
The last seven columns compare previously exported pages only. The run
read stream payloads in object order, inflated Flate streams and compared
JPEG payloads as stored. It excluded file dates and trailer IDs.
Of the 82 changed stream sets, 75 used fewer forms and seven changed
only image streams. Three `filter-feMorphology` exports changed streams
while keeping the same byte count. Form XObjects fell from 2,111 to 1,759
and combined size from 118,599,569 to 118,371,482 bytes.

* The CLI rendered 2,861 of 2,873 inputs and passed **2,265/2,265** checks.
  The run verified 5,714 archived reference images and added six new
  WebKit and resvg renders.
* Native drawing with `--filter-downsampling 4` produced 2,861 pairs in
  2,874 attempts. Of those, 2,849 scored below 1% on both backgrounds,
  including **2,163/2,163** at 2×. Each path passed **2,224/2,241**
  checks. The 3× Ibex request exceeded the size limit. All 17 unmet
  checks passed on the [separate fitted export](Replay/ibex-auto-fit.tsv).
* All rejections and 49 missing-content reports were unchanged. The 47
  diagnostic, 12 page budget, 12 raster and 19 font controls kept their
  previous results. The 195 images extracted from 71 raster-bearing pages
  matched the earlier decoded bytes.

## Revision fe65e87

[fe65e87](https://github.com/bbdev-codex/SwiftDraw/tree/fe65e87dccdfa0b178baaeae3a5e286781a9a034)
changed 19 of the 2,861 previous renders on each path. All 19 were
in the 2× resvg suite. Sixteen use context paints, two pass colors
through successive instances and one repeats the start of a path.
Each CLI result moved closer to resvg and further from WebKit.
[Per-file results](Review/paint-fe65e87.tsv) and the
[regional checks](Review/Context.md) include the two unchanged
context fixtures as well. Percentages compare CLI output with each
reference at a channel threshold of 32 after blur. A dash means the
file has no region manifest.

### Colors, patterns and arrows

| Checks on each path | aa55743 | fe65e87 | WebKit | resvg |
| --- | ---: | ---: | ---: | ---: |
| [18 context files](context-regions.json) at 2× | 30/124 | 124/124 | 28/124 | 116/124 |
| [Two new samples](routing-regions.json) at each of 1×, 2× and 3× | 16/38 | 38/38 | 13/38 | 38/38 |

The CLI, direct bitmap and PDF replay each gave the SwiftDraw counts
above. The full native run used 400-pixel squares for 17 context files
and a 300-pixel square for the text-decoration case. We projected both
corners of each check to the actual grid and rounded them individually.
A second render at the CLI sizes gave the same pass counts.

* In the nested color example the outer green stroke supplies the fill
  and the blue fill supplies the stroke. At 400 × 400, both native paths
  matched all 90,000 interior pixels and 5,120 stroke pixels. Removing
  the outer colors left these same pixels clear. For a pixel center
  `(x, y)` in the 200-unit viewBox, use `d = max(|x−100|, |y−100|)`.
  Check `d < 75` inside and `79 < d < 81` on the edge. Allow five
  levels per RGBA channel and ignore RGB on clear pixels.
* In the rotated object-box pattern, the projected vertices predicted
  all 9,216 tested pixels in each native output, up from 2,882.
  Use tile coordinates `(x+y−75)/23` and `(y−x+105)/23`. Inspect pixel
  centers in the central 46% of each dimension, leaving at least 0.12
  tile widths from integer and half-integer lines on both axes. Allow
  20 levels per channel over white. The current outputs matched exactly,
  as did all 8,836 plain and 9,116 rotated user-space samples.
* The repeated point in `orient=auto-on-M-L-L-with-zero-length-L` put
  the arrow on a horizontal axis. Its first usable direction goes from
  (40, 60) to (160, 140). In each native output 2,276 of 2,276 pixel
  centers now agree with the tilted triangle, up from 2,089. Rotate
  each offset from (40, 60) by `−atan2(80,120)` to get `(u, v)`.
  Within 13 units of the origin on each original axis, use
  `min(u+10, (0.3×(10−u)−|v|)/√1.09)` as the signed margin.
  Skip absolute margins below one unit. Positive margins should have
  premultiplied blue minus premultiplied red above 90 on an 8-bit scale.

### Corpus totals at fe65e87

The [23 groups](Replay/verification-fe65e87.tsv) include 261 samples.
The table keeps the historical probes separate. Four text-decoration
checks already occur in the external group. The additional manifests
contribute 120 unique external checks and 114 sample checks across the
three scales. Each SwiftDraw path passed all 234.

* The CLI rendered 2,867 of 2,879 inputs and passed 2,265/2,265 original
  checks. We verified 5,720 archived reference images and rendered 12
  new references for the two samples.
* Native drawing produced 2,867 pairs from 2,880 attempts. Of these,
  2,855 scored below 1% over both backgrounds, including all 2,165 at 2×.
  Direct drawing and replay each passed 2,224/2,241 original checks.
  The 17 oversized 3× Ibex checks passed on the
  [separate fitted export](Replay/ibex-auto-fit.tsv).
* The 19 changes scored zero between direct drawing and replay over
  both mattes. Twelve pairs were pixel-identical. In the other seven
  the largest RGB difference over either matte was five levels.
  Compared with the previous pairs, total absolute RGB error decreased
  for two documents and increased for five.
* The previous pages grew from 118,388,276 to 118,408,402 PDF bytes.
  The last seven columns compare the original set only. Seventeen
  changed pages had different stream payloads. Two pattern pages
  retained the same streams and changed the `/Matrix` entries in the
  pattern dictionaries. The six new exports added 39,606 bytes.
* Rejections and all 49 missing-content reports stayed the same.
  The diagnostic, page-budget, raster and font controls retained their
  results. All 195 images extracted from 71 pages matched the earlier
  decoded bytes. The opacity checks passed at all three scales. The
  2× crisp geometry replay still differs by up to two levels in 12 pixels.

## Revision 4a5e656

[4a5e656](https://github.com/bbdev-codex/SwiftDraw/tree/4a5e656359125525537349b1478556d24d9f4af0)
draws a standalone flood as a rectangle and indexes SVG text position lists
by Unicode code point. The [paired measurements](Replay/changes-4a5e656.tsv)
cover every previous case with a changed PNG or PDF stream. The pixel
columns count differing RGBA pixels. CLI scores use a channel threshold
of 32 after blur. A dash means the corresponding PNGs were unchanged
and needed no rescoring, or no separate control was used.
The [two new samples](Review/Positions.md) have independent position
and coverage checks. The [sample table](Review/Thresholds.md) includes
the additional flag for thin lines at a threshold of eight.

### Flood edges

The [text-filter sample](../../Samples.bundle/text-filter.svg) now scores
below 1% between direct drawing and replay at all three scales. At 1×
the white and black scores fell from 2.163% and 2.197% to 0.029% and
0.008%. At 3× the CLI score against resvg went from 1.048% to zero.
The [hairline sample](../../Samples.bundle/filter-flood-hairlines.svg)
exports its four flood fills and two ordinary rules without image streams.

| PNGs identical to geometry controls | fe65e87 | 4a5e656 |
| --- | ---: | ---: |
| CLI | 22/29 | 29/29 |
| Direct bitmap | 23/29 | 29/29 |
| PDF replay | 18/29 | 29/29 |

To repeat the controls, replace the filtered element with a rectangle at
the bounds in the table of paired measurements. Use the resolved flood
color and opacity. Preserve transforms, masks and element opacity. The
`with-mask-on-parent` coordinates already include the translation.
For `filter-feTurbulence`, omit the rectangle whose negative frequency
disables its output. For the text cases, the bounds come from the earlier
PDF clipping rectangles converted to SVG coordinates. These controls
isolate edge coverage from font metrics.

At 2× the transformed flood and the two object bounding box subregion
tests previously had 1,362, 864 and 1,904 differing pixels between
direct drawing and replay. All three now match exactly. Across the 12
changed native pairs, total absolute RGB error over white and black
fell for ten and stayed at zero for two.

### Text rotation

In `text/text/rotate-with-multiple-values-and-complex-text`, the letters
start at code point offsets 0, 3 and 6. The list
`rotate="10 0 20 0 30"` therefore rotates them by 10°, 0° and 30°.
The middle accented letter used to tilt 20°. Running fe65e87 with the
equivalent list per grapheme, `10 20 0 30 30`, reproduced the new CLI,
direct and replay PNGs byte for byte.

At 2× the CLI difference against WebKit went from 14.998% to zero.
Against resvg it went from 49.182% to 49.572%. Both references show
the middle letter upright and differ in typeface and glyph spacing.
In the [new position sample](../../Samples.bundle/text-scalar-positions.svg)
both A and B columns align across rows despite the different numbers
of code points in the accents and emoji.

### Corpus totals at 4a5e656

The [23 groups](Replay/verification-4a5e656.tsv) include 263 samples.
Of 2,867 previous outputs, eight CLI PNGs, seven direct bitmaps and
12 replay PNGs changed. Rejections and all 49 missing-content reports
stayed the same.

* The CLI rendered 2,873 of 2,885 inputs and passed 2,265/2,265 original
  checks. We verified 5,732 archived reference images and added 12 new
  WebKit and resvg renders.
* With `--filter-downsampling 4`, native drawing produced 2,873 pairs
  from 2,886 attempts. Of these, 2,862 scored below 1% on both backgrounds,
  including all 2,167 at 2×. Each native path passed 2,224/2,241 original
  checks. The other 17 passed on the
  [fitted 3× Ibex export](Replay/ibex-auto-fit.tsv).
* All three paths passed the 234 additional unique [context](context-regions.json)
  and [routing](routing-regions.json) checks. The opacity tests passed
  at every scale. The known 2× crisp geometry replay difference remains
  at 12 pixels with a maximum channel change of two.

The last seven columns compare only previous pages. Combined size fell
from 118,448,008 to 118,050,470 PDF bytes. Of 60 changed stream sets,
38 involved flood fills, 18 dropped entirely transparent images and
one changed the text rotation. The three W3C `filters-blend-01-b`
exports changed only the creation day in an embedded ICC profile.
All 195 raster images decoded from 71 pages matched the earlier bytes.
The six new pages added 180,672 bytes.

All 47 diagnostic, 12 page budget, 12 raster and 19 font controls kept
their check results. In both `unused-valid` and `unused-unreadable`, a
final flood replaces the unused image. At 2× the blue rectangle spans
pixels 116–179 horizontally and 28–91 vertically. Both replays went
from 444 incorrect pixels to zero and shrank from 7,064 to 3,718 bytes.

## Revision c835f81

[c835f81](https://github.com/bbdev-codex/SwiftDraw/tree/c835f81c8baa7461d501cb72d9bfa23243022cfd)
gives each direct child of a flex container its own layout box.
In the [Gateway sample](../../Samples.bundle/foreign-object-flex-items.svg),
the name and port occupy separate lines in the left card. The right card
uses [independently positioned boxes](../../Documentation/ForeignObject.md#direct-children-of-a-flex-container)
as a control. All three paths passed the [card and text checks](Review/Positions.md#a-name-above-a-port-number)
at all three scales.

Comparing the entire image between direct drawing and PDF replay gave
zero difference after blur and thresholding on black and white. Before
blurring, 11 pixels at 1×, 14 at 2× and 22 at 3× differed by one RGB
level out of 255. Each PDF used 15,218 bytes with no embedded image streams.

The [23 groups](Replay/verification-c835f81.tsv) include 264 samples.
All 2,873 previous PNGs on each path matched 4a5e656 byte for byte,
including the one-pixel flex containers and the diagrams.net fixture.
The previous PDF pages totaled 118,231,142 bytes. To compare the entire
files, replace the digits of the Quartz creation and modification times
and the two hexadecimal trailer IDs with zeros. All 2,873 pairs then
matched, including the object dictionaries and compressed streams.

* The CLI rendered 2,876 of 2,888 inputs and passed 2,265/2,265 original
  checks. We verified 5,744 archived WebKit and resvg images and used
  the six new references for the Gateway sample.
* Native drawing with `--filter-downsampling 4` produced 2,876 pairs
  in 2,889 attempts. Of these, 2,865 scored below 1% on both backgrounds,
  including all 2,168 at 2×. Each native path passed 2,224/2,241 original
  checks. The 17 oversized 3× Ibex checks passed on the
  [fitted export](Replay/ibex-auto-fit.tsv).
* All paths passed the 234 additional [context](context-regions.json)
  and [routing](routing-regions.json) checks. The [hairline and label
  controls](Review/Positions.md) passed at all three scales. The 47
  diagnostic, 12 page budget, 12 raster and 19 font controls kept their
  results. All 195 images extracted from 71 raster-bearing pages matched
  their previous decoded bytes. Rejections, all 49 missing-content reports
  and the 12-pixel crisp geometry difference in 2× replay were unchanged.

## Revision 49437cc

[49437cc](https://github.com/bbdev-codex/SwiftDraw/tree/49437cc10b335c621582443d5153441ce674f7a0)
uses the full label's bounds when clipping, masking or painting text on a
path. In the [text path sample](../../Samples.bundle/textpath-bounds.svg),
the clip leaves **TI**, the mask leaves **DE** and the curved word changes
from blue to orange between **I** and **D**. The
[RTL flex sample](../../Samples.bundle/foreign-object-flex-rtl.svg)
places **A** at the right edge and **B** to its left in the row and below
it in the column.

Both drawings repeat the expected result on the right using fixed
coordinates. The [position checks](check-positions.py) with
`--label-bounds` measure the overlap of each visible letter and fill,
reject empty controls and check the areas that should stay clear.
The `c835f81` CLI failed six text regions and all eight flex regions
at every scale. At `49437cc`, all 20 regions passed at 1×, 2× and 3×
in the CLI, direct drawing and PDF replay.

The reference renderers disagreed. WebKit colored part of the curved
**I** orange in both panels. A comparison of the two panels alone
would have missed this error. resvg left both flex panels empty.
With the default channel threshold of 32, the SwiftDraw CLI scored
zero against resvg for the text and against WebKit for the flex layout
at each scale.

Direct drawing and PDF replay scored zero on black and white for both
samples. Before blurring, the text drawing differed at 35, 94 and 125
partially covered edge pixels at 1×, 2× and 3× respectively. Every
channel difference above 32 after compositing occurred on the masked
**DE** in the left panel. Each text PDF used 18,793 bytes, including
a raster measuring 872 × 496 pixels with a grayscale soft mask. The flex PDF used
5,945 bytes and contained no image objects. Its only difference was
a single pixel off by one level at 2×.

### Corpus totals at 49437cc

The [23 groups](Replay/verification-49437cc.tsv) include 266 samples.
All 2,876 previous PNGs on each of the three paths matched `c835f81`
byte for byte. The 2,876 previous PDFs totaled 118,276,796 bytes.
Every pair matched after masking only the two Quartz timestamps and
the trailer IDs. The six new PDFs added 74,214 bytes.

* The CLI rendered 2,882 of 2,894 inputs and passed all 2,265 original
  checks. We verified 5,750 archived WebKit and resvg images and captured
  12 fresh references for the new samples.
* Native drawing with `--filter-downsampling 4` produced 2,882 pairs
  from 2,895 attempts. Of these, 2,871 scored below 1% on both black and
  white, including all 2,170 at 2×. Each native path passed 2,224 of
  2,241 original checks. The other 17 passed on the
  [fitted 3× Ibex export](Replay/ibex-auto-fit.tsv).
* Each path passed the 234 additional [context](context-regions.json)
  and [routing](routing-regions.json) checks. The diagnostic, page budget,
  font and raster controls kept their results. All 195 images extracted
  from 71 PDFs matched their previous decoded bytes. The 49 reports of
  missing content, rejections and the 12-pixel difference in the 2×
  crisp geometry replay were unchanged.

## Revision e3c83b3

[e3c83b3](https://github.com/bbdev-codex/SwiftDraw/tree/e3c83b325b88d8de17afa7117479c952a659e596)
keeps a fitted child span's width when adjusting the surrounding text.
It also uses the parent's font to place subscripts and superscripts.

In the [nested length sample](../../Samples.bundle/text-length-nested-spans.svg),
**BC** keeps its 56 units inside a 168-unit line. At 2× WebKit placed
the last **A** over the **C** in the top row. resvg clipped most of the
outer letters in the scaled row. In the
[script sample](../../Samples.bundle/text-script-metrics.svg), WebKit
left the nested power below the **N** and resvg used a different face
from the embedded Silkscreen. The fixed controls show the intended
spacing and baselines in the same drawing.

We compared each row with its fixed control at 1×, 2× and 3×.
For the nested spans, compare the full width over the 32 units
starting at y = 6 and 82 with the rows 32 units below. For the
scripts, compare x = 18–140 over y = 42–91 and 111–154 with the
same regions 170 units to the right. Across these 12 comparisons,
25,668 pixels differed by more than one channel level in the
`49437cc` CLI. At `e3c83b3`, none did in the CLI, direct drawing
or PDF replay. The two script regions matched their controls exactly.
The [position checks](check-positions.py) with `--fitted-text` also
check for visible ink in each region.

### Why the earlier reference scores changed

The only earlier drawing to change was
[text-baselines.svg](../../Samples.bundle/text-baselines.svg).
At 2× its CLI difference increased from 30.45% to 31.24% against
WebKit and from 0.47% to 3.50% against resvg. We checked the positions
against the actual font metrics and the PDF paths.

Times on this Mac uses 2,048 units per em. Its OS/2 offset is 477
font units up for superscripts and 140 down for subscripts. Using
the parent's 28-unit size in place of 18 raises the **2** in **E = mc²**
and the **x** in the nested exponent by another 2.3291 SVG units.
It lowers the **2** in **H₂O** by 0.6836. The nested **2** rises 3.4937
units in total because its own shift also changes from a 13-unit
basis to 18.

At each scale, all 2,038 PDF operators stayed the same. Only 240 vertical
coordinates changed. Each movement matched the expected adjustment to
within 0.0001 SVG units. All changed PNG pixels in the CLI, direct
drawing and PDF replay fell within the old or new bounds of these four
glyphs. The explicit percentage and length shifts stayed in place.

### Corpus totals at e3c83b3

The [23 groups](Replay/verification-e3c83b3.tsv) include 268 samples.
Of the 2,882 previous outputs on each path, 2,879 matched byte for byte.
The same 2,879 PDFs matched after normalizing Quartz timestamps and
trailer IDs. Each of the three changed PDFs grew by 19 bytes. Replacing
the page stream and updating the cross-reference offsets reproduced
all three normalized files exactly. The six new exports added 68,721
bytes and contained no image objects.

* The CLI rendered 2,888 of 2,900 inputs and passed all 2,265 original
  checks. We verified 5,762 archived reference images and captured
  12 fresh WebKit and resvg renders.
* With `--filter-downsampling 4`, native drawing produced 2,888 pairs
  from 2,901 attempts. Of these, 2,877 scored below 1% on both black and
  white, including all 2,172 at 2×. Each native path passed 2,224 of
  2,241 original checks. The other 17 passed on the
  [fitted 3× Ibex export](Replay/ibex-auto-fit.tsv).
* Each path passed all 234 additional [context](context-regions.json)
  and [routing](routing-regions.json) checks. Diagnostics, font, page
  budget and raster controls retained their results. All 195 images
  extracted from 71 PDFs matched their previous decoded bytes. The
  49 missing-content reports, rejections and 12-pixel difference in
  the 2× crisp geometry replay were unchanged.

## Revision 987b005

[987b005](https://github.com/bbdev-codex/SwiftDraw/tree/987b005a813364f01a53518a9b32ccfa166a281a)
exposes [whether any painting operation remains](../../Documentation/NativeRendering.md#reviewing-recovered-content)
after loading. This lets a reader distinguish a malformed path on its own
from the same path next to a usable shape.

We repeated the 270-sample comparisons against WebKit and resvg on macOS
at the 32 and 8 channel cutoffs. At each cutoff all 269 PNGs from each
of the four renderers, including the upstream control and this fork, were
byte-identical to the corresponding capture in the [previous comparison](#revision-2bb053e).
The invalid sample stayed rejected. All scores and flags matched, including
the 14 and 12 differences flagged against upstream.

Separately we loaded each `.svg` in Samples.bundle, the offline core and
the field, W3C and resvg download directories, including support files.
We used `.untrusted` and retried unresolved dimensions with a 300 × 150
viewport. Of 2,167 files, 7 threw, 40 reported missing content and 2,117
had at least one painting operation without that diagnostic. Among those
2,117, **85 also reported a skipped invalid or unsupported element**.
Rejecting every skipped element would discard useful drawings.

Three remaining resvg cases had no paint commands and no skipped elements.
These were `none-on-svg`, `no-children` and `systemLanguage/on-svg`.
The transparent `preserveAspectRatio=xMaxYMax-slice` example still issued
paint commands outside the viewport. This illustrates why checking the
command list cannot replace inspecting the pixels.

## Revision 2bb053e

[2bb053e](https://github.com/bbdev-codex/SwiftDraw/tree/2bb053eff09edb2e7f9b2902dcf3a4036652dc23)
corrects the placement of a label before a `textPath`. The
[before and after images](Review/Positions.md#a-space-shared-by-two-labels)
show why even a small shift matters. The straight label in a transit
diagram moved by 2.778 units. The other two labels followed the same
two curves as before.

* At 1×, 2× and 3× the difference from WebKit for `textpath-mixed`
  fell from 4.74%, 6.81% and 7.26% to zero at the default threshold.
  The difference from resvg fell from 4.65%, 7.00% and 7.66% to zero,
  0.0072% and 0.0066%. The two pixels at 2× and four at 3× are on
  the unchanged south arc. No alpha values changed.
* On `textpath-separator`, only the first HUB moved. Its 109 PDF
  coordinates moved left by 10.002 units. The three Gate 3 labels
  stayed in place. The largest remaining difference from WebKit was
  192 of 67,339 ink pixels at 3× (0.285%). These are edges of all
  three HUB labels, including the unchanged controls. Resvg scored
  zero at all three scales.
* In the CLI, direct drawing and PDF replay the
  [ten edge and label checks](path-space-regions.json) went from
  72/90 to 90/90. Each reference passed all 30. The
  [sensitivity comparison](Review/Thresholds.md#spaces-between-straight-and-curved-labels)
  reports all 270 samples, including the existing review flags.

### Corpus totals at 2bb053e

The [23 groups](Replay/verification-2bb053e.tsv) include the original
`textpath-mixed` and the new `textpath-separator`. Excluding just
the new fixture reproduced 104 of 113 [previous hashes](Replay/verification-fd17514.tsv).
Each remaining digest covered one of the three sample renderers at
one scale. The only changed input to each digest was the rendered
`textpath-mixed` PNG.

* Of the 2,891 previous outputs, 2,888 matched byte for byte in each
  of the CLI, direct drawing and replay. The full PDF comparison
  flagged the same three pages after normalizing Quartz timestamps
  and trailer identifiers. The changed x coordinates and the resulting
  offsets and lengths accounted for every difference. Each changed
  PDF was 18 bytes smaller.
* The CLI produced 2,894 images from 2,906 inputs. All 2,265 original
  checks passed. Direct drawing and replay produced 2,894 pairs from
  2,907 attempts at `--filter-downsampling 4`. Of these, 2,883 scored
  below 1% on both black and white, including all 2,174 pairs at 2×.
  Four pairs remained [empty on both paths](#checking-empty-replays).
  The tool now flags those pairs even with matching scores.
* Each native path passed 2,224 of 2,241 original checks. The
  remaining 17 passed on the [fitted Ibex page](Replay/ibex-auto-fit.tsv).
  All three paths passed 234 additional context and routing checks.
  The 49 missing-content reports were unchanged. All 195 embedded
  raster images in 71 PDFs retained their decoded bytes.

### Checking empty replays

The direct drawing and the PDF can lose the same artwork. A 20 × 12
viewport containing only a 10 × 12 rectangle translated 40 units right
gave zero difference over both white and black. The earlier comparison
tool reported no reason to inspect it. The revised tool requests review
if either surface has zero alpha everywhere. The original scores and
the PNGs stay available.

Of the 2,891 successful pairs at `fd17514`, four were empty on both
paths. None was empty on just one. All four were in the 2× resvg suite.
They now require review in addition to the 60 pairs already flagged for
differences or missing content. The 13 rejections are separate.

| File in the resvg test suite | Reason for transparency |
| --- | --- |
| `painting/display/none-on-svg` | The root specifies `display="none"`. |
| `structure/svg/no-children` | The root has no painted children. |
| `structure/svg/preserveAspectRatio=xMaxYMax-slice` | The viewport shows the bottom 100 units. Both shapes end above y = 100. |
| `structure/systemLanguage/on-svg` | The entire root requires `ru-RU`. This run used a different preferred language. |

These findings depend on the source and, for the last case, the host.
Recheck the flags and the image contents on each run. Even a single
painted pixel clears this particular warning. Use the region checks for
partially missing labels, arrowheads and outlines.

## Revision fd17514

[fd17514](https://github.com/bbdev-codex/SwiftDraw/tree/fd175146a0bec0939de4cfc1b690f703f1153186)
resolves [accessible text](../../Documentation/NativeRendering.md#reading-accessible-text)
without changing how a document paints. On the new
[status badge](../../Samples.bundle/aria-status-label.svg), the two
referenced spans supply “Build passed” in order. The title stays “CI”
and the description reads “All 18 tests passed.” A public client verified
all three fields with the untrusted input limits, the XML parser,
a scaled and expanded copy and two loads of the same file URL.

Both revisions rendered the badge at 1×, 2× and 3×. Each CLI image,
direct bitmap and PDF replay matched its counterpart byte for byte.
Each 9,130-byte PDF matched after normalizing Quartz timestamps and
trailer IDs. All three pages drew the background and both words as
paths. Direct drawing and replay differed by at most one channel
level on black and white.

Both words had the same white pixel bounds in SwiftDraw, WebKit and
resvg at each scale. The standard blurred comparison flagged 20 of
3,840 pixels against WebKit at 1× (0.52%), all in two rows within the
word bounds. It flagged none at 2× or 3× and none against resvg.
These scores were identical for both revisions. The reference images
used white corners. SwiftDraw preserved transparent corners.

### Corpus totals at fd17514

The [23 groups](Replay/verification-fd17514.tsv) include 269 samples.
Excluding the added badge reproduced all 113 input, image and reference
hashes from [e3c83b3](Replay/verification-e3c83b3.tsv). The fitted export
has no separate CLI or reference hash. All 2,888 earlier
outputs matched byte for byte on each path. All 2,888 earlier PDFs
matched after the same normalization.

* The CLI produced 2,891 images from 2,903 inputs and passed all 2,265
  original checks. We verified 5,774 archived reference images and
  captured six new WebKit and resvg renders.
* With `--filter-downsampling 4`, native drawing produced 2,891 pairs
  from 2,904 attempts. Of these, 2,880 scored below 1% on both black
  and white, including all 2,173 at 2×. Each native path passed 2,224
  of 2,241 original checks. The remaining 17 passed on the
  [fitted 3× Ibex export](Replay/ibex-auto-fit.tsv).
* Each path passed all 234 additional [context](context-regions.json)
  and [routing](routing-regions.json) checks. Diagnostics, fonts, page
  budgets and raster controls retained their results. All 195 images
  extracted from 71 PDFs matched their previous decoded bytes. The
  49 missing-content reports, rejections and 12-pixel difference in
  the 2× crisp geometry replay were unchanged.

## Revision fde96e2

[This comparison](https://github.com/bbdev-codex/SwiftDraw/tree/fde96e299ac31d9fb15414b4755aed52b3dfafd1)
covers a deep reference and paint server fix. The library now also
resolves font metrics, scoped CSS variables, geometry and media rules
added since [the previous report](#revision-987b005).

The [embedded chart](../../Samples.bundle/embedded-viewports.svg) draws
the same three bars twice. The left half loads an SVG image with its
own viewports and gradient. The right uses literal geometry. Compare
these unmodified 2× CLI captures of the same input.

| Upstream 0.31.0 | fde96e2 |
| --- | --- |
| ![Empty left panel next to three bars](Review/Nesting/upstream.png) | ![Two matching panels with three bars](Review/Nesting/embedded.png) |

Both panels match pixel for pixel in the new drawing at 1×, 2× and 3×.
The [second sample](../../Samples.bundle/text-pattern-tiles.svg) uses
text as a pattern inside other letters. The pattern on the right
makes it possible to distinguish clipped fills from missing glyphs.

![Striped H tiles fill the I and N next to an outlined K and a grid of tiles.](Review/Nesting/pattern.png)

The [worker test](../../SwiftDraw/Tests/LayerTree/LayerTree.WalkTests.swift)
also checks longer reference chains for pattern fills, strokes, vertical
text and text on a path. [Separate tests](../../SwiftDraw/Tests/EmbeddedSVGTests.swift)
read a pixel through the full depth of embedded viewports, grouping
elements, links and paint resources, including replay from PDF. The
tests request 512 KiB on a secondary thread. The depth limits are
unchanged.

### Bitmap and PDF replay

On macOS 27.2.1 (Apple M2, Swift 6.4.2) we built the Release tools and
ran the [offline comparison](README.md#comparing-native-pdf-output-with-direct-drawing)
with one job, filter downsampling limited to 4, and a channel cutoff
of 32. A pair qualifies when less than 1% of pixels differ on **each**
of black and white. Each scale, selected subset and fitted page is a
separate measurement. The 2× row also includes the full 1,820-file
resvg suite. These counts include deliberate failure cases.

| Scale | Requested pages | Rendered pairs | Pairs below 1% | Sample regions per native path |
| --- | ---: | ---: | ---: | ---: |
| 1× | 380 | 378 | 368 | 763/763 |
| 2× | 2,200 | 2,192 | 2,192 | 763/763 |
| 3× | 381 | 378 | 377 | 763/763 |
| Total | 2,961 | 2,948 | 2,937 | 2,289/2,289 |

The [measurement tables](Review/Nesting/) include the counts by
group, per-file sample scores, region totals and all eleven PDF
exceptions. All 2,942 common CLI images, direct bitmaps, PDF replay
PNGs and normalized PDFs matched [the previous candidate](https://github.com/bbdev-codex/SwiftDraw/tree/2b70fafaacc0589e6508403e936f139b7c438626)
exactly. For
the page comparison we discarded only the Quartz timestamps and
trailer identifiers. A second run reproduced all 119 successful
selected cases and the same four rejections. All 195 embedded raster
objects on 71 inspected pages matched their prior captures.

The 49 missing-content diagnostics and four pairs blank on both paths
remain in the comparison. At 1× the flagged drawings are Mermaid 12,
clock, dish, component transfer, convolution, image filter, spot focus,
troll, the W3C component transfer test and the resvg feTile case.
Convolution also exceeded 1% at 3×. Its default kernel spacing uses
bitmap pixels. A PDF stores a filter image at page creation time, so
the spacing can change on replay at another scale. See the
[convolution spacing controls](#convolution-spacing).

All 153 local checks in the 25 core drawings passed at each scale
on the CLI, bitmap and PDF paths. Across the regular groups the CLI
passed 3,144/3,144 checks. Each native path passed 3,103/3,120.
The 17 unavailable checks are for the full Ibex page at 3×, which
exceeds the output cap. A separate fitted page passed all 17.
The context controls passed 124/124 per path. The ruler, badge and
aspect-ratio controls passed another 195/195 per path.

### Reference renderers

The [sample comparison](README.md#running-all-sample-checks-together)
used WebKit 22625.2.8.11.9 and resvg 0.51.0 with font smoothing off.
We reused the saved references for unchanged inputs and also ran
fresh 2× comparisons at both thresholds. All three revisions below
rendered 287 of the current 288 samples. The malformed `invalid.svg`
was rejected each time. The counts give matches with **either** engine
at the same 1% cutoff.

| 2× channel cutoff | 0.31.0 | 987b005 | fde96e2 |
| --- | ---: | ---: | ---: |
| 32 | 223 | 262 | 263 |
| 8 | 196 | 223 | 225 |

The comparator flagged 18 and 16 differences against upstream, and
three at each threshold against `987b005`. See the [length controls](Review/Lengths/)
for the latter. The native renderings reproduce the literal values
for the relative shadow offsets, Helvetica x-height and quoted
`"system-ui"` family fallback at all three scales. The [CSS checks](Review/CSS/)
cover inherited custom properties, cyclic fallbacks, viewport geometry
and screen styling. The renderer and WebKit both passed all 34 extended
local checks on instances and labels at each scale.

On the full external set at 2×, 1,734 of 1,814 rendered CLI images
matched at least one reference at the default channel cutoff.
Two misses have agreeing references. A single arc has no intermediate
vertex for a middle marker. A text path on its reverse side changes
the order of positions along the curve. The [review probes](README.md#inspecting-disagreements)
check the position of both words and the individual markers. All 23
checks on the five review drawings passed at each scale.
