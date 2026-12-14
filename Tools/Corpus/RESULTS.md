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
