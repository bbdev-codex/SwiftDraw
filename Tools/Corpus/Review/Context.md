# Context paint in instances and markers

In [the 18 resvg cases](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests/tests/painting/context),
a blue star can be the wrong result even when its host declares a blue
fill. The referenced path has `fill="context-stroke"`. It takes its
interior from the green stroke of the `use` and draws a blue outline.

The [124 region checks](../context-regions.json) follow
[SVG 2 §13.2](https://www.w3.org/TR/SVG2/painting.html#SpecifyingPaint)
and the [bounding box algorithm](https://www.w3.org/TR/SVG2/coords.html#BoundingBoxes).
The context element is the referencing `use` or the shape carrying the marker.
A reference to context paint can itself point to another context paint.
A gradient or pattern keeps its original context's user space and bounds,
even when the child has different bounds or its own transform.
Without a context, both paint keywords resolve to no paint.

## Baseline at aa55743

At 2×, [SwiftDraw aa55743](https://github.com/bbdev-codex/SwiftDraw/tree/aa5574311694b209c2ea4da32e3c7d957efa6c4c)
scored below 1% difference from WebKit on **16 of 18** images and from
resvg on **one**. Only two images passed every check in SwiftDraw.
All 18 direct renders scored zero difference against native PDF replay
over both black and white. None reported missing content. The two paths
can agree even when both lose every arrow's color.

The table counts passed checks at 2×. Each of the three SwiftDraw paths
produced the same count in every row. WebKit used 22625.2.8.11.9 on
macOS 27.2.1 with font smoothing off. The resvg column uses 15 reference
PNGs from the pinned suite and resvg 0.51.0 CLI output for the two text
cases and `with-viewbox`. We verified the SHA-256 hashes of all inputs
and references against the [archived run](../RESULTS.md#revision-aa55743).

| File | Checks | SwiftDraw | WebKit | resvg |
| --- | ---: | ---: | ---: | ---: |
| in-marker | 8 | 2 | 2 | 8 |
| in-nested-marker | 8 | 2 | 2 | 8 |
| in-nested-use | 4 | 0 | 0 | 4 |
| in-nested-use-and-marker | 9 | 1 | 1 | 9 |
| in-use | 4 | 0 | 0 | 4 |
| on-shape-with-zero-size-bbox | 3 | 2 | 2 | 3 |
| with-gradient-and-gradient-transform | 8 | 2 | 2 | 8 |
| with-gradient-in-nested-use | 4 | 4 | 4 | 4 |
| with-gradient-in-use | 8 | 1 | 1 | 8 |
| with-gradient-on-marker | 6 | 1 | 1 | 6 |
| with-gradient-on-text-decoration-in-use | 4 | 4 | 2 | 4 |
| with-pattern-and-transform-in-use | 11 | 0 | 0 | 11 |
| with-pattern-in-use | 11 | 2 | 2 | 11 |
| with-pattern-objectBoundingBox-in-use | 11 | 0 | 0 | 3 |
| with-pattern-on-marker | 6 | 1 | 1 | 6 |
| with-text | 8 | 6 | 6 | 8 |
| with-viewbox | 8 | 1 | 1 | 8 |
| without-context-element | 3 | 1 | 1 | 3 |
| **Total** | **124** | **30** | **28** | **116** |

* **Colors and nested references.** In `in-marker`, the five distinct
  tips should be blue with a green border. At each tip the blue coverage
  was zero in SwiftDraw and WebKit, and 92–97% in resvg. The nested
  variant with squares needs the green stroke of the red triangle.
  The `use` plus marker variant passes blue through two successive
  context references. The outer red stroke must stay out of the image.
* **Degenerate and absent contexts.** A vertical line still has a
  solid green stroke even though its geometric box has zero width.
  Its arrow must be green. The rectangle in `without-context-element`
  should leave only the image frame visible. The opaque black center
  explained a 90.96% difference from resvg. Two matte checks distinguish
  transparency from an opaque white rectangle in native output.
* **Gradients.** In `with-gradient-in-use` the two stars and a square
  share the box from (25, 20) to (185, 180). The red midpoint belongs at
  x = 105 everywhere, or y = 100 after the gradient turns 90°. The
  gradient on the five rotated arrowheads has a different host, the
  original star spanning x = 20 to 180. Its upper arrow is red, the left
  arrow white and the right arrow green. A black matte distinguishes
  the white arrow from a gap in images that preserve alpha.
* **Text.** In `with-text`, the panel and the word share the same
  green-ended ramp. Checks for all four outlined letters and the
  underline passed before the change. The inside of the capital T was
  too light. The final t was too green. The other text case reuses
  [four existing checks](../review-regions.json) for a black child span
  and a gradient underline. Count these four only once when combining
  manifests. Font choice and metrics can affect the text checks.
* **Pattern placement.** Repeating tiles must line up through overlapping
  objects. The group rotated by −45° cancels its host's 45° rotation
  for the geometry. The paint retains the host's rotation. Separate
  checks measure gray, green and open areas, and sample individual
  tile interiors. `with-viewbox` doubles the period of the same
  user-space pattern on the page.

## Why the bounding box pattern differs from resvg

The rotated star in the group's local space has vertices (185, 100),
(25, 150), (125, 20), (125, 180) and (25, 50). After accounting for
both stars and the square, the ranges of x + y and y − x are
[75, 305] and [−105, 125]. These are the axes of the context's
bounding box before dividing by √2. A tenth of either extent is
23 in these coordinates. A point (x, y) in the final 200 × 200
drawing has fractional coordinates inside a tile given by

```text
u = fractional part of ((x + y − 75) / 23)
v = fractional part of ((y − x + 105) / 23)
```

Both below 0.5 means gray. Both at least 0.5 means green. Otherwise
the cell is clear. All eight small rectangles lie inside the intended
cells at 1×, 2× and 3×. The resvg output misses those eight checks
while passing the three checks for overall color coverage.

For an independent check, take pixel centers in the central square from
27% to 73% of each dimension, excluding points within 0.12 of an integer
or half-integer in either tile coordinate. Composite over white and
allow 20 levels per RGB channel. Of 5,184 such pixels, SwiftDraw matched
1,455, WebKit 1,471 and resvg 1,856.

Rotating the entire enclosing rectangle instead of the vertices gives
wider ranges of [45, 365] and [−165, 155]. Substituting those origins
and a period of 32 explains **4,746 of 4,746** interior pixels in resvg.
This is evidence for a different box in the reference. For comparison,
resvg matched all 5,092 tested interior pixels of the rotated
`userSpaceOnUse` pattern, whose origin is zero and period is 20√2 on
the same axes.

## After resolving paint at each placement

At [fe65e87](https://github.com/bbdev-codex/SwiftDraw/tree/fe65e87dccdfa0b178baaeae3a5e286781a9a034)
the 2× SwiftDraw CLI passed **124 of 124 checks**. All 18 files passed
their own checks. Fifteen images were within 1% of resvg, one within 1%
of WebKit. The two recursive cases under `painting/color` also scored
0.00% against resvg. They are separate from the 18 cases in this manifest.

Three images still differed from resvg by more than 1%.

- The transformed bounding box pattern differed by 65.44%. Using the
  vertex calculation above, SwiftDraw now matched 5,184 of 5,184 tested
  pixels. The equivalent checks for the unrotated and rotated user-space
  patterns matched all 4,356 and 5,092 pixels respectively.
- In `with-text` (1.30%), both renderers drew the four outlined letters
  with the same ramp. At a raw threshold of 32, 1,486 of 1,494
  significantly different pixels were in rows 153–157 and 159–163 of
  the 300-pixel image. Those rows contain the two underline placements.
- In `with-gradient-on-text-decoration-in-use` (13.15%), the span has
  black text with a green-to-blue underline. Of 1,351 significantly
  different pixels, 1,336 lay in rows 185–187 and 190–193. The line
  sits at a different distance from the baseline. Both ends of the
  gradient and the glyphs passed their color checks.

For those counts, composite both PNGs on white, compare each RGB channel
at the same coordinate and count a pixel if any absolute difference exceeds
32. Row numbers start at zero at the top. The percentages above come from
the tool's blurred comparisons, which use a different denominator. The
two text flags remain visible in the report.

### Arrow and line checks at three scales

The [routing manifest](../routing-regions.json) covers two original samples.
In [marker-leading-points](../../../Samples.bundle/marker-leading-points.svg)
the repeated points in the second row must leave all three directions
unchanged. Each triangle gets a tip check, a tail check and a check for an
incorrect horizontal tip. The [SVG 2 direction rule](https://www.w3.org/TR/SVG2/paths.html#PathDirectionality)
uses the first available tangent when leading segments have zero length.

In [context-signal](../../../Samples.bundle/context-signal.svg) check both
sockets, wire bends and arrowheads. Six samples follow the ramp across the
three blocks. The gaps are centered on x = 128 and x = 232. Taking a
sample only on the shaft could miss an absent marker.

SwiftDraw and resvg passed all 38 checks at 1×, 2× and 3×. WebKit passed
13 at each scale. The top and bottom rows of SwiftDraw's direction sample
matched byte for byte in RGBA at 1× and 2×. At 3×, 41 pixels differed
by at most three levels in any channel. In WebKit at 2×, 1,287 pixels
differed by more than 32, consistent with the incorrect arrow directions.

## Reproducing the check

Use the [pinned download](../README.md#external-test-suites), resvg
0.51.0 and the Mac [developer tools](../README.md). The source suite
includes the resvg licenses. Run these commands from the SwiftDraw
root. Keep the `painting/context` directories so the report names match
the manifest. Use the CLI and PDF tools built from the revision being
checked. The region checker writes `checks.json` and returns 1 on
missed candidate checks. Review both reports even on failure.

```sh
out=$(mktemp -d)
mkdir -p "$out/tests/painting"
cp -R .build/corpus-inputs/resvg/tests/painting/context "$out/tests/painting/"
tools=Tools/swiftdraw-diff/.build/release
regions=Tools/Corpus/context-regions.json
"$tools/swiftdraw-diff" report --swiftdraw-path .build/release/swiftdrawcli \
  --resvg --resvg-png sibling --jobs 1 --scale 2 --out "$out/cli" "$out/tests"
"$tools/swiftdraw-diff" check "$regions" "$out/cli"
"$tools/swiftdraw-pdf-diff" --scale 2 --filter-downsampling 4 \
  --regions "$regions" --out "$out/native" "$out/tests"
```

The CLI uses a 150-point square except for `with-viewbox`, which
declares 200 × 200. The commands above align the native captures with
the CLI. For the original native captures, the full-suite manifest
rendered all except the text-decoration case at 200 points. We scaled
both corners of each check to that grid and rounded to the nearest
integer. The retained text-decoration case already used 150 points.

The two routing samples are available offline. With the same tools, copy
just those files and run the checks on all three output sizes.

```sh
mkdir "$out/routing"
cp Samples.bundle/marker-leading-points.svg Samples.bundle/context-signal.svg "$out/routing/"
regions=Tools/Corpus/routing-regions.json
for scale in 1 2 3
do
  "$tools/swiftdraw-diff" report --swiftdraw-path .build/release/swiftdrawcli \
    --resvg --jobs 1 --scale "$scale" --out "$out/cli-$scale" "$out/routing"
  "$tools/swiftdraw-diff" check "$regions" "$out/cli-$scale"
  "$tools/swiftdraw-pdf-diff" --scale "$scale" --filter-downsampling 4 \
    --regions "$regions" --out "$out/native-$scale" "$out/routing"
done
```
