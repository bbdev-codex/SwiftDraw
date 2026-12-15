# How the comparison changes with sensitivity

## Spaces between straight and curved labels

The [270-sample run](thresholds-2bb053e.tsv) compares upstream
`0.31.0` with `2bb053e` at 2×. All 269 rendered PNGs per engine
matched byte for byte between runs. One intentionally invalid input
counts only in the unchanged column.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 187 | 42 | 11 | 16 | 14 | 209 → 248 of 269 |
| 8 | 187 | 44 | 11 | 16 | 12 | 183 → 210 of 269 |

Only one of the previous 268 valid drawings changed. At the default
threshold, the difference for `textpath-mixed` fell from 6.81% to
zero against WebKit and from 7.00% to 0.007% against resvg. At eight
it fell from 1.15% to 0.17% and from 1.74% to 0.60%, respectively.
All four engines used the same inputs. The upstream and reference PNGs
matched the previous run.

The new `textpath-separator` scored zero against both references at
the default threshold. At eight it differed by 1.335% from WebKit
and 0.277% from resvg. The two references differed by 1.543%.
See the [label positions and annotated comparisons](Positions.md#a-space-shared-by-two-labels).
Both runs exited with status 1. The flagged and mixed lists at each
threshold were the same as at `fd17514`.

## Accessible names

The [269-sample run](thresholds-fd17514.tsv) adds a
[build badge](../../../Samples.bundle/aria-status-label.svg). Its document
title is “CI”. The root references two spans for “Build passed” and a
description for “All 18 tests passed.” Tests check all three strings.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 187 | 41 | 11 | 16 | 14 | 209 → 246 of 268 |
| 8 | 187 | 43 | 11 | 16 | 12 | 183 → 208 of 268 |

The invalid SVG counts only in the unchanged column. Against the previous
fork revision `e3c83b3`, all 268 valid PNGs including the new badge were
byte-identical. All 268 older score rows are unchanged at both thresholds.
The badge scored zero against both references at 32. At eight its
difference was 2.05% against WebKit and 0.11% against resvg for both
SwiftDraw versions. WebKit and resvg differed from each other by 2.25%.

## Nested text and script placement

In the [268-sample comparison](thresholds-e3c83b3.tsv), the 267 valid
PNGs from each renderer were byte-identical between the two thresholds.
The malformed sample contributes to the unchanged column only.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 186 | 41 | 11 | 16 | 14 | 208 → 245 of 267 |
| 8 | 186 | 43 | 11 | 16 | 12 | 182 → 207 of 267 |

The new flags at 32 are the two [position controls](Positions.md#parent-fonts-and-nested-lengths)
and the older `text-baselines.svg`. At eight the Silkscreen example
falls within the comparison tolerance of 0.5 percentage points. The
CLI uses resvg as its text reference. Neither reference matches the
fixed controls in both samples.

We also replaced the four script keywords in the older sample with
lengths calculated independently from the Times-Roman OS/2 table. At
1×, 2× and 3× the new rendering and that control had identical pixels.
The previous revision of the fork differed in 316, 952 and 1,847 pixels.
See [PDF path measurements](../RESULTS.md#revision-e3c83b3). The other
264 previously rendered files have identical PNGs and unchanged scores.

## Curved labels and right-to-left keys

The [266-sample comparison](thresholds-49437cc.tsv) includes two new
[paired drawings](Positions.md#a-clip-and-a-mask-on-a-curved-label).
All 265 rendered PNGs from each renderer are identical between thresholds.
One intentionally malformed input is excluded from the last column.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 187 | 41 | 11 | 16 | 11 | 208 → 246 of 265 |
| 8 | 187 | 43 | 10 | 16 | 10 | 182 → 207 of 265 |

The new mixed result is the legend. Upstream and resvg omit the keys,
while [the fork](https://github.com/bbdev-codex/SwiftDraw/tree/49437cc10b335c621582443d5153441ce674f7a0)
and WebKit draw them. The curved label improves at both thresholds.
At eight it still differs from resvg by 27.05% even though the color
and position checks pass. The metric counts differences in antialiasing
and glyph shape as well as missing features.

There are no new regression flags. All 263 earlier PNGs from upstream,
the fork and resvg are byte-identical to the previous run. Five WebKit
PNGs changed between captures. At eight, that changed scores on
`filter-chart-shadow`, `filter-edge-cases`, `filter-feTurbulence` and
`mask-device-bounds` by less than 0.05 percentage points, with no
change to any classification. The scores for `text-paint-runs`
were unchanged at both thresholds.

## Flex columns in diagram labels

The [264-sample table](thresholds-c835f81.tsv) compares upstream
`0.31.0` with [`c835f81`](https://github.com/bbdev-codex/SwiftDraw/tree/c835f81c8baa7461d501cb72d9bfa23243022cfd)
on the same system as the preceding run. Both thresholds used identical
PNGs. The original 263 rows, including the rejected input, are unchanged.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 187 | 40 | 11 | 15 | 11 | 207 → 244 of 263 |
| 8 | 187 | 42 | 10 | 15 | 10 | 181 → 206 of 263 |

The extra mixed result is the [Gateway label pair](Positions.md#a-name-above-a-port-number).
At 32, upstream matches resvg because both omit all the text. The fork
scores zero against WebKit. At eight, the difference from WebKit falls
from 65.36% to 3.18%. Inspecting each row independently shows that the
fork retains the name, port and italic number at all three scales.

## Counting code points and covering fractional pixels

The [263-sample table](thresholds-4a5e656.tsv) compares
[0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0) with
[`4a5e656`](https://github.com/bbdev-codex/SwiftDraw/tree/4a5e656359125525537349b1478556d24d9f4af0).
Each renderer produced 262 PNGs at 2×. The rejected input remains in
the table. The images matched byte for byte between thresholds.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 187 | 40 | 11 | 14 | 11 | 206 → 243 of 262 |
| 8 | 187 | 42 | 10 | 14 | 10 | 180 → 206 of 262 |

Of the preceding 261 rows only `text-filter` changed. It moved
slightly closer to both references at both thresholds. Of the two
additions, `text-scalar-positions` moved closer to both references.
The remaining differences include the position of the accent in
resvg and the laptop covering the face in WebKit.

The tenth flag at eight comes from `filter-flood-hairlines`.
The difference against resvg fell from 1.70% to 0.64% at 32 and rose
from 3.12% to 3.99% at eight. Against WebKit it stayed at 4.45% at
32 and rose from 4.62% to 4.63% at eight. At each scale, SwiftDraw
is the only one of the three renderers that reproduces the ordinary
rectangles in both filtered panels pixel for pixel.
See the [paired samples, controls and screenshots](Positions.md).

## Including the connector samples

The [261-sample table](thresholds-fe65e87.tsv) compares
[0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0) with
[fe65e87](https://github.com/bbdev-codex/SwiftDraw/tree/fe65e87dccdfa0b178baaeae3a5e286781a9a034).
All 259 previous rows stayed identical, including the rejected input
and the flags described below. Each renderer produced 260 PNGs at 2×.
The two scoring passes used the same bytes.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 188 | 38 | 10 | 14 | 11 | 206 → 242 of 260 |
| 8 | 188 | 41 | 9 | 14 | 9 | 180 → 206 of 260 |

Both new rows are mixed at both thresholds. At the default threshold
`context-signal` changed from 0.00% to 69.73% against WebKit and from
69.77% to 0.00% against resvg. The upper arrow should be teal and the
lower one orange. In `marker-leading-points` three pairs of arrows should
point in matching directions. Its score against WebKit rose from 0.78%
to 2.87% while the score against resvg fell from 2.08% to 0.00%. For
these two drawings either SwiftDraw revision matched at least one
reference. The [individual checks](Context.md#arrow-and-line-checks-at-three-scales)
identify which one has the right colors and geometry.

## Earlier run at aa55743

The [paired table](thresholds-aa55743.tsv) covers SwiftDraw [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [aa55743](https://github.com/bbdev-codex/SwiftDraw/tree/aa5574311694b209c2ea4da32e3c7d957efa6c4c).
We used WebKit 22625.2.8.11.9 and resvg 0.51.0 on macOS 27.2.1 at 2× with
font smoothing off. Each of the four renderers produced 258 PNGs. Both
comparisons rejected the intentionally malformed `invalid.svg`. The two
runs used byte-identical SVGs and PNGs, including the nested key samples.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 188 | 38 | 10 | 12 | 11 | 204 → 240 of 258 |
| 8 | 188 | 41 | 9 | 12 | 9 | 178 → 204 of 258 |

The unchanged count includes the rejected input. The last column counts
rendered drawings only, using the better of the two comparisons even for
text. For its own verdict the tool uses only resvg on samples with text.
The regression tolerance is 0.5 percentage points at both thresholds.
Both comparison commands exit 1 for the flags.

In the table, `base` and `head` are the upstream and fork percentage
differences from WebKit. The corresponding `Resvg` columns compare against
resvg. `webkitResvg` measures disagreement between references. Each
score column ends in its channel threshold. `pixelsChanged` measures
the change between SwiftDraw versions independently of that threshold.

## Reviewing the changes

* Both [pixel grids](../RESULTS.md#revision-b39a85e) agree with WebKit.
  At the default threshold, small seams in the old rendering fall below
  the cutoff and the remaining disagreement with resvg looks worse.
  With greater sensitivity both become improvements. The other three
  category changes are `dash-declarations`, `textpath-circle` and
  `text-decoration`. See [dash checks](../RESULTS.md#revision-208f0d4).
* The two bidirectional samples, writing direction and color glyphs move
  closer to WebKit and farther from resvg at the default threshold.
  Check the [reading order and glyphs](../../../Documentation/SVGText.md#reference-differences-worth-checking).
  In [foreign-object-flex](../../../Samples.bundle/foreign-object-flex.svg),
  SwiftDraw and WebKit display the two-line [HTML labels](../../../Documentation/ForeignObject.md).
  The upstream version and resvg display the single-line SVG fallbacks.
* In `text-closed-path` both references omit some lettering.
  In `textpath-length` both ignore an explicit fitted length. See
  [the text measurements](../../../Documentation/SVGText.md#reference-differences-worth-checking)
  and [individual regions](../sample-regions.json).
* The [root filter](../RESULTS.md#revision-a62413b) and
  [negative gradient radius](../RESULTS.md#gradient-templates-and-invalid-radii)
  still need separate interpretation. The two references and the fork
  make different choices on these inputs.

No existing sample changed category, verdict or rendering status from
`9a946cb` to `aa55743` at either threshold. The additional
[opacity control](../RESULTS.md#revision-aa55743) scored zero against both
references at 2×. Its PDF seam defect was visible only at 1× and 3×.
Always include the alpha and region checks.

## Reproduce the paired table

Use the same checkout of the fork and the same [comparison tool](../../swiftdraw-diff)
for both runs. In the repository root, with resvg on the path, run

```sh
swift build -c release --package-path Tools/swiftdraw-diff -j 1
out=$(mktemp -d)
for n in 32 8
do
  rc=0
  Tools/swiftdraw-diff/.build/release/swiftdraw-diff compare \
    --base 0.31.0 --head HEAD --jobs 1 --resvg --scale 2 \
    --channel-threshold "$n" --out "$out/$n" Samples.bundle || rc=$?
  test "$rc" -le 1 && test -s "$out/$n/compare.json" || exit 1
done
python3 -B Tools/Corpus/Review/compare-thresholds.py "$out/32" "$out/8" > "$out/comparison.tsv"
```

The [pairing script](compare-thresholds.py) verifies the run settings,
sample inventory, rendering status, outputs and changed-pixel counts
before emitting the table. If the output bytes change between runs,
investigate that difference before attributing a score change to sensitivity.
