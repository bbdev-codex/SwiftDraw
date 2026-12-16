# SVG corpus for visual review

The [fixtures](Fixtures) are inputs for the developer-only
[swiftdraw-diff](../swiftdraw-diff) package. Rendering needs a logged-in macOS
session. The committed SVGs work offline once the tools have been built. No
browser libraries, network access or fixture downloads are needed by SwiftDraw.
See the [comparison results](RESULTS.md) for measured differences and their causes.
The [context paint review](Review/Context.md) includes a worked example where
the reference renderers disagree. It also shows how to use the offline
[connector and marker checks](routing-regions.json) at three scales.
The [letter and line comparisons](Review/Positions.md) check each renderer
against controls in the same sample, including thin lines that both
external references round to whole pixels.
The [path and flex checks](Review/Positions.md#a-clip-and-a-mask-on-a-curved-label)
measure each visible letter and catch unwanted ink even when two
incorrect panels match exactly.

Use a full Git clone with the upstream tag, macOS 26 or later and Swift 6.2
or later. The first build of the comparison package resolves swift-subprocess
and swift-system. The library itself has no such dependencies. The tool caches
committed binaries by Git revision. Use a new `--cache DIR` or `--no-cache`
when changing the SDK, toolchain or installed fonts and when independently
checking a published result.

From the repository root, with resvg installed, build the CLI for the controls
below and compare the same inputs on both revisions. An explicit `--out` path
must be new. Without it the tool replaces its own scratch report.

```sh
swift build -c release -j 1 --product swiftdrawcli
cli=.build/release/swiftdrawcli
swift build --package-path Tools/swiftdraw-diff -c release -j 2
diff_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-diff
"$diff_tool" compare --base 0.31.0 --resvg --scale 2 --jobs 2 --out .build/corpus-2x Tools/Corpus/Fixtures
```

Keep the PNGs alongside `compare.json` for investigation. Inspect each reference
in context. For example, the Mermaid graphs must contain **Read**, **Valid?**,
**Store**, **Retry**, **input**, **Yes** and **No**. Two engines dropping every
XHTML label can give identical pixels. The draw.io diagram needs two pale blue
boxes, an arrow and two lines of text in each box. The Graphviz diagram uses
ordinary SVG text, where system font metrics and anchor handling can differ.

### Renderer failures

Wait for a local CLI build to finish before starting `compare` or `report`.
Both commands check `--swiftdraw-path`, `--webkit-render-path` and
`--resvg-path` before replacing a scratch report or creating `--out`.
Each supplied path must lead to an executable file.

Exit 2 indicates a tool error. A failed launch, a signal, or a renderer
claiming success without producing an intact PNG stops the run. Each revision
and requested reference must produce at least one usable image across the
corpus. A partial output folder may remain for diagnosis. Choose a new
`--out` for the next run.

An ordinary nonzero SwiftDraw or resvg exit for one SVG still appears in
the report when other inputs render. Keep a valid control alongside
deliberately invalid examples. The tool verifies PNG chunk lengths and
checksums through the end marker. An incomplete cache entry is retried.
An unusable pre-rendered PNG can fall back to the resvg CLI when requested.
In a completed comparison, exit 1 identifies regressions.

## Checking pale fills

Both `compare` and `report` accept `--channel-threshold`. Start with the
usual run. Repeat with a smaller threshold when a light fill, thin border
or faint label might have disappeared into the background.

```sh
"$diff_tool" compare --base 0.31.0 --resvg --scale 2 --jobs 1 \
  --channel-threshold 8 --out .build/pale-2x Samples.bundle/dash-declarations.svg
```

The default is 32. The option accepts integers from 0 through 32. A pixel
counts as different when at least one 8-bit RGB channel changes by more than
the selected value after blurring. Ordinarily a pixel counts towards the
denominator if either rendering has a channel below 245. At thresholds
below 10, the cutoff rises to 255 minus the threshold so the denominator
includes newly detectable marks. The threshold applies to every reference
pair, including WebKit against resvg. The independent unblurred count of
changes between revisions, verdict percentages and region checks keep
their existing settings. The JSON reports record `channelThreshold`.
Older reports without it used 32.

On the [dash panel](RESULTS.md#revision-208f0d4), the fill is only 31
levels from white. The default WebKit comparison scored zero difference
both before and after the width fix. At 8 it went from 91.72% to zero.
The resvg result stayed near 96.49% because of a different background
color. Lower thresholds also pick up antialiasing. Always inspect the
individual marks and use the [region checks](#checking-labels-and-dash-declarations)
to verify their intended shape and position.

## Comparing native PDF output with direct drawing

`swiftdraw-pdf-diff` links this checkout of SwiftDraw. It uses only native
rendering and runs serially. Rebuild it after editing the library.
Give each run a new output folder. Existing folders are refused.

```sh
swift build --package-path Tools/swiftdraw-diff -c release -j 1 --product swiftdraw-pdf-diff
pdf_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-pdf-diff
"$pdf_tool" --out .build/pdf-core-2x --regions Tools/Corpus/regions.json Tools/Corpus/Fixtures
"$pdf_tool" --out .build/pdf-samples-2x --regions Tools/Corpus/sample-regions.json Samples.bundle
```

Use `--filter-downsampling 4` to exercise a reader that permits up to fourfold
linear downsampling of filtered content under resource pressure. The option applies
to both direct and PDF drawing. The default is one. The report records the factor.
Use separate output directories for each setting, and compare the textures to an
independent reference even when the two native outputs agree.

The tool parses an SVG once with `.untrusted` limits and uses a 300 × 150
viewport only for unresolved dimensions. It draws directly into a transparent
sRGB bitmap and exports a single PDF page at twice the intrinsic size,
clamping the page's long edge to 32–2048 points. The lower bound keeps a
microscopic SVG from rounding to an empty PDF media box. Page coordinates
retain the aspect ratio and fractional dimensions. A short edge below
0.000001 points fails the comparison. A 16 MiB limit applies to the PDF
bytes. Core Graphics reopens the page, checks the media box and draws it
into a second bitmap.

The raster defaults to 2× the intrinsic dimensions. Set `--scale 1` or
`--scale 3` to test other resolutions. Automatic sizing caps the long
edge at 2400 pixels and bounds the short edge after rounding the long one,
so the total stays within 4,194,304 pixels in either orientation. For
example, 1050 × 1000 at 3× fits in 2099 × 1998 pixels. A supplied region
manifest sets the exact point dimensions for listed outputs so the same
checks also apply to diagrams with fractional dimensions. An explicit
size exceeding either cap fails the comparison.

Inspect `pages/` for the PDFs and `direct/` and `pdf/` for transparent PNGs.
`pdf-scores.json` records the percentage of differing ink pixels after
composition on white and black. Black detects missing white marks that
would disappear against a white background. Black composites are inverted
before scoring to exclude empty space. The same blur and channel threshold
apply as in `swiftdraw-diff`. Nonzero scores produce red highlights in
`diff-white/` and `diff-black/`. Inspect the originals when interpreting
differences due to sampling of filters, masks and antialiasing.

With `--regions`, the tool also produces `checks.json` for both drawing
paths. Both must pass. To repeat checks without drawing again,
run `swiftdraw-diff check` with the manifest and report directory.
Both renderings can omit the same content. Consult the reference renderings
when a label, arrow or other region fails in both.

Exit 1 requests review if either score is at least `--match` percent
(default 1), a render fails, either image is fully transparent, the
parser reports missing content, or either native image fails a region check.
Check the two alpha flags even for a score of zero. Both paths start from
the same parsed SVG, so a missing layer can leave two identical empty
images. The [intentional empty cases](RESULTS.md#checking-empty-replays)
illustrate why inspection still matters. Opaque white paint is visible
over black and counts as content.
The tool keeps processing other drawings after a per-file error. For
example, `Samples.bundle/invalid.svg` intentionally fails to parse.
Exit 2 indicates a command or report error.

### Checking an application's own PNGs

Export a PNG for each manifest entry from the application under test.
Use the manifest name plus `.png`, including any subdirectories. For
example, save the two-pixels-per-point preview of
[the translucent badge](../../Samples.bundle/gradient-alpha-overlay.svg)
as `captures/2x/gradient-alpha-overlay.png`. Retain the alpha channel
for checks over black and white.

```sh
"$diff_tool" check-png --scale 2 Tools/Corpus/paint-regions.json captures/2x
```

Use a separate directory for each scale (1, 2 or 3). The tool reads the
PNG files directly and applies the same colour, matte and coverage
rules as `check`. Each image must have exactly the declared point size
multiplied by the requested scale. Only listed drawings are checked.

Read `captures/2x/checks.json` for the expectations and measurements.
The candidate and renderer are both `png`. Exit 0 means every mark
passed. Exit 1 means a mark failed or an expected image was missing,
unreadable or the wrong size. Exit 2 indicates a setup or report error.
The command refuses to write into a directory with an existing
comparison report or `checks.json`.

### Gradient opacity and PDF replay

`Samples.bundle/gradient-alpha-overlay.svg` has four probes. A ten-percent
grey shine covers both halves of a blue status badge. A gradient with a
transparent start and a translucent amber stop combines with fill opacity.
The same ramp lies over a partial blue fill below. A clipped radial light
sits on the right with another translucent highlight above it.

```sh
"$pdf_tool" --out .build/pdf-paint-2x --regions Tools/Corpus/paint-regions.json Samples.bundle/gradient-alpha-overlay.svg
```

The [paint checks](paint-regions.json) cover both sides of the badge,
three positions along the ramp, its effect over the blue backing, the
clip boundary and the highlight. Use the authored sRGB colours and
opacities with source-over composition, then composite onto white (12
checks) or black (8 checks). For example, `#1b527c` at 55% opacity over
black gives `#0f2d44` in the gap between the shapes. Repeat at 1× and
3× to test replay below and above the PDF page scale. At `0c36539`, all
20 checks passed with direct drawing at every resolution. PDF replay
passed only the four checks outside the overlays.

### Gradient templates and invalid radii

The [11 checks](gradient-recovery-regions.json) distinguish three linear
ramps and three radial fills. In the first drawing only the left ramp
inherits both endpoint coordinates. The middle ramp resets both and the
right ramp resets just one. In the second drawing, the left rectangle
takes its green fallback, the middle corrects the template radius and
the right uses the last stop. See the [reference differences](RESULTS.md#gradient-templates-and-invalid-radii).

```sh
for scale in 1 2 3; do
  "$pdf_tool" --scale "$scale" --out ".build/pdf-recovery-${scale}x" \
    --regions Tools/Corpus/gradient-recovery-regions.json \
    Samples.bundle/gradient-coordinate-recovery.svg Samples.bundle/gradient-radius-recovery.svg
done
```

### Small shapes on a large page

The [first mask sample](../../Samples.bundle/mask-device-bounds.svg)
puts two rings beside a rotated window and a red shape whose mask falls
outside the page. The [second](../../Samples.bundle/mask-fill-extent.svg)
adds a rectangular cutout, a separate stripe and an outline that extends
beyond its fill. The [33 checks](mask-regions.json) measure the right
and bottom edges down to a single column or row, the clear openings and
the separate marks. White and black backgrounds distinguish a transparent
gap from a white fill.

```sh
for scale in 1 2 3; do
  "$pdf_tool" --out ".build/pdf-mask-${scale}x" --scale "$scale" \
    --regions Tools/Corpus/mask-regions.json \
    Samples.bundle/mask-device-bounds.svg Samples.bundle/mask-fill-extent.svg
done
```

To measure repeated masks, generate the [stress inputs](#large-and-malformed-inputs)
and keep the first row of twelve tiles for a small comparison. The first
four lines are the opening tag and mask definition. The final line closes
the SVG. On macOS, `time -l` reports maximum resident set size in bytes.

```sh
sed -n '1,16p;$p' .build/corpus-stress/render/masks.svg > .build/row.svg
/usr/bin/time -l "$pdf_tool" --out .build/pdf-row --scale 1 .build/row.svg
/usr/bin/time -l "$pdf_tool" --out .build/pdf-grid --scale 1 .build/corpus-stress/render/masks.svg
```

### Text paint, blending and the viewport

[The 51 replay checks](replay-regions.json) cover five samples in both native
drawing paths. Run them separately from the [gradient overlay](#gradient-opacity-and-pdf-replay)
so each manifest retains its own report.

```sh
for scale in 1 2 3; do
  "$pdf_tool" --scale "$scale" --out ".build/pdf-replay-${scale}x" \
    --regions Tools/Corpus/replay-regions.json \
    Samples.bundle/blend-coverage.svg Samples.bundle/compositing-groups.svg \
    Samples.bundle/text-paint-runs.svg Samples.bundle/text-paint-servers.svg \
    Samples.bundle/viewport-background.svg
done
```

* The color dodge, color burn and plus lighter bands have probes at 25%,
  50% and 75% coverage. At each position the first band interpolates from
  the navy backing to white and the second from navy to black. In the last
  band, add the coverage to each normalized navy component and cap it at 1.
  The ticks above and below the bands must remain visible.
* The first teal circle multiplies with the amber backdrop. The isolated
  one keeps its own color. Where the last two circles overlap, only the
  top circle should contribute to the group before its opacity is applied.
* The first gradient spans several text runs, including italic and rotated
  letters. The text checks also cover pattern fills and strokes, paint
  order, dashed outlines, a clipped word and a missing paint server with
  a green fallback. Inspect letter shapes separately when fonts vary.
* The teal background extends through both margins beside the square viewBox.
  Its half opacity is measured over white and black. The two white strokes
  must meet over the orange center and remain visible over black.

### Pattern placement after a context flip

The [translated panel](../../Samples.bundle/pattern-offset-panel.svg)
should show an amber band along the top of each tile and a teal square
near its lower left. The [other two samples](pattern-regions.json) check
the direction of the triangles, the cyan squares and the order of the
checkerboard colors. These 16 probes detect a shared pattern error even
when the direct and replayed images match.

```sh
for scale in 1 2 3; do
  "$pdf_tool" --scale "$scale" --out ".build/pdf-pattern-${scale}x" \
    --regions Tools/Corpus/pattern-regions.json \
    Samples.bundle/pattern-offset-panel.svg Samples.bundle/pattern-orientation.svg \
    Samples.bundle/pattern.svg
done
```

### Running all sample checks together

The native sample run uses 715 checks across 54 drawings. The CLI adds
eight [harbor lights](#checking-the-filter-work-limit) checks at the
browser viewport. Combine [text](sample-regions.json), [filter](filter-regions.json),
[overlay](paint-regions.json), [template](gradient-recovery-regions.json),
[mask](mask-regions.json), [pattern](pattern-regions.json),
[replay](replay-regions.json), [visibility](visibility-regions.json),
[composition](compositing-regions.json), [viewport](viewport-regions.json),
[label and dash](label-dash-regions.json), [pixel heart](heart-regions.json),
[document lengths](document-regions.json), [definition lengths](definition-regions.json),
[line height](line-height-regions.json), [filter lengths](filter-length-regions.json),
[system fonts](system-font-regions.json), [normal line height](normal-height-regions.json),
[font sources](normal-font-source-regions.json),
[font subsets](font-subsets-regions.json),
[glyph advances](font-advance-regions.json),
[glyph heights](font-heights-regions.json), [CSS](css-regions.json) and
[nested instances](instance-regions.json) before rendering.
Separate manifests preserve the 249 checks before `9dc19d8`, the 277
checks from `9dc19d8` through `c156ca7`, the 314 at `a62413b`, the
366 at `c94a862`, the 449 at `208f0d4`, the 470 at `4a7b390`,
the 481 at `dd90e2b`, the 509 at `5deb826`, the 537 at `0046f42`, the 547 at
`8cf80d2`, the 563 at `b567858`, the 571 at `cd5d39e`, the 605 at `c3988e1`
the 641 at `320517a` and the 681 at `9a60984`.
The [length review](Review/Lengths/README.md)
shows the references and how to spot a one-pixel PDF error.

The [CSS review](Review/CSS/) compares each stylesheet with an equivalent
drawing using fixed colors and positions. Ten more regions on
[computed declarations](../../Samples.bundle/css-computed.svg) distinguish
a malformed rule from an invalid value after substitution. Twelve regions
on the [gate panels](../../Samples.bundle/referenced-label.svg) require
four runs of lettering, the panel fill and the signal light in each instance.
The 512 KiB worker tests in the package exercise deeper trees.

The [arrow ruler](LengthUnits/README.md) checks absolute, type and viewport
units separately. Follow its instructions for the additional 24 checks.

For the original set of 42 local preview inputs, use the 470 checks in
`heart-sample-regions.json` and include the harbor lights
as well as the two [arrow and line drawings](Review/Context.md#arrow-and-line-checks-at-three-scales)
and the [spaces before a path](#spaces-before-a-path) sample. The
combined set has 526 checks per scale. Each section below or in the
linked review gives the viewport and commands to reproduce its checks.

```sh
python3 - <<'PY'
import json
from pathlib import Path

Path(".build").mkdir(exist_ok=True)

def combine(target, names):
    checks = {}
    for name in names:
        path = Path("Tools/Corpus") / (name + "-regions.json")
        group = json.loads(path.read_text())
        if checks.keys() & group.keys():
            raise ValueError(f"Duplicate drawing in {path}")
        checks.update(group)
    Path(".build", target).write_text(json.dumps(checks, indent=2))
    return checks

groups = ("sample", "filter", "paint", "gradient-recovery", "mask", "pattern", "replay")
legacy = combine("legacy-sample-regions.json", groups)
previous = combine("previous-sample-regions.json", (*groups, "visibility"))
paint = combine("paint-sample-regions.json", (*groups, "visibility", "compositing"))
groups = (*groups, "visibility", "compositing", "viewport")
viewports = combine("viewport-sample-regions.json", groups)
labels = combine("label-sample-regions.json", (*groups, "label-dash"))
heart = combine("heart-sample-regions.json", (*groups, "label-dash", "heart"))
groups = (*groups, "label-dash", "heart", "document")
document = combine("document-sample-regions.json", groups)
groups = (*groups, "definition", "line-height")
line = combine("line-sample-regions.json", groups)
groups = (*groups, "filter-length")
filters = combine("filter-sample-regions.json", groups)
groups = (*groups, "system-font")
system = combine("system-sample-regions.json", groups)
groups = (*groups, "normal-height")
normal = combine("normal-sample-regions.json", groups)
groups = (*groups, "normal-font-source")
source = combine("source-sample-regions.json", groups)
groups = (*groups, "font-subsets")
subsets = combine("subsets-sample-regions.json", groups)
groups = (*groups, "font-advance")
advance = combine("advance-sample-regions.json", groups)
groups = (*groups, "font-heights")
heights = combine("height-sample-regions.json", groups)
current = combine("all-sample-regions.json", (*groups, "css", "instance"))

# The 200 × 200 native viewport maps to 150 × 150 in the browser.
name = "filter-linear-skew-budget"
sample = json.loads(Path("Tools/Corpus/filter-page.json").read_text())[name]
for record in [sample, *sample["checks"]]:
    key = "rect" if "rect" in record else "size"
    assert all(v % 4 == 0 for v in record[key])
    record[key] = [3 * v // 4 for v in record[key]]
for prefix, checks in [("legacy-", legacy), ("previous-", previous),
                       ("paint-", paint), ("viewport-", viewports),
                       ("label-", labels), ("heart-", heart),
                       ("document-", document), ("line-", line),
                       ("filter-", filters), ("system-", system),
                       ("normal-", normal), ("source-", source),
                       ("subsets-", subsets), ("advance-", advance),
                       ("height-", heights), ("", current)]:
    assert name not in checks
    checks[name] = sample
    Path(".build", prefix + "cli-sample-regions.json").write_text(json.dumps(checks))

combine("all-resvg-regions.json", ("resvg", "review"))
PY

regions=.build/all-sample-regions.json
for scale in 1 2 3; do
  output=".build/all-samples-${scale}x"
  "$diff_tool" --resvg --scale "$scale" --jobs 1 --out "$output" Samples.bundle
  "$diff_tool" check .build/cli-sample-regions.json "$output"
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --out "$output-pdf" --regions "$regions" Samples.bundle
done
```

The deliberately malformed `invalid.svg` requires review in each PDF
run. Check the failed filenames and review counts in `pdf-scores.json`
even when all region checks pass.

The resvg manifest joins 51 checks on 17 cases from the
[external suite](#external-test-suites).
Reuse the 2× reference report from that section and run a matching native
comparison. The full set contains deliberately invalid inputs.

```sh
"$diff_tool" check .build/all-resvg-regions.json .build/resvg-2x
"$pdf_tool" --scale 2 --filter-downsampling 4 --out .build/pdf-resvg-2x \
  --regions .build/all-resvg-regions.json \
  .build/corpus-inputs/resvg/tests
```

### Checking composition and hidden geometry

The [37 composition checks](compositing-regions.json) cover five drawings.

* In [overlapping clips](../../Samples.bundle/clip-overlap-mask-types.svg),
  each bar spans two overlapping rectangles. The overlap should have no gap.
  The alpha mask preserves both halves. The luminance masks remove the black
  upper halves and apply different opacities to the lower halves.
* In [embedded images](../../Samples.bundle/image-embedded-blends.svg), the
  three squares should match their swatches. Only the middle image multiplies
  with the yellow field. The third lightens the green inside its own document.
* The [local filter images](../../Samples.bundle/filter-local-image.svg)
  paint two blue dots. One unused image and another outside the filter bounds
  contain unresolved references. Neither should trigger a missing-content report.
* The [root filter](../../Samples.bundle/filter-root-background.svg) covers
  a red CSS background. SwiftDraw treats that background as viewport paint.
  The replacement image leaves the left half blue and the right half clear.
* In [transparent references](../../Samples.bundle/transparent-reference.svg),
  the invisible instance extends the flood to 80 units. An invisible missing
  link and malformed image should stay silent.

To compare `c156ca7` and `a62413b` on identical inputs, keep the five files
and region manifest fixed. Set `revision`, `cli` and `pdf_tool` for each build.
Use a single copy of the comparison tool for both. Inspect the region results
even when a command exits with status 1. The earlier version misses checks.

```sh
regions=Tools/Corpus/compositing-regions.json
set -- Samples.bundle/clip-overlap-mask-types.svg Samples.bundle/filter-local-image.svg \
  Samples.bundle/filter-root-background.svg Samples.bundle/image-embedded-blends.svg \
  Samples.bundle/transparent-reference.svg
for scale in 1 2 3; do
  output=".build/compositing-$revision-${scale}x"
  "$diff_tool" report --swiftdraw-path "$cli" --resvg --jobs 1 \
    --scale "$scale" --out "$output" "$@"
  "$diff_tool" check "$regions" "$output"
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --regions "$regions" --out "$output-pdf" "$@"
done
```

Check `missingContent`, `directTransparent` and `pdfTransparent` in
`pdf-scores.json`. All three should be `false` on each drawing at
`a62413b`. The clear interior regions use both mattes. WebKit and resvg
save white backgrounds, so their black-matte counts reflect that
limitation. See the [paired measurements](RESULTS.md#revision-a62413b).

### Checking nested and inactive viewports

The [52 viewport checks](viewport-regions.json) exercise three
self-contained 240 × 100 drawings.

* [Nested SVGs](../../Samples.bundle/viewport-containers.svg) place
  one bar each through a switch, pattern, mask and marker. A 12 × 30
  viewBox maps onto a 24 × 60 viewport. Each rectangle extends past
  the right and bottom edges. Check that each bar lines up with its
  swatch and that both overflow areas stay clear.
* The [instance test](../../Samples.bundle/viewport-instances.svg)
  shows four blue squares. A `use` supplies a nonzero size to a symbol
  and an SVG. Zero dimensions on a `use` that points to a regular group
  have no effect. The lower row tests disabled instances and a switch
  whose selected branch has no height.
* The [paint resource test](../../Samples.bundle/viewport-inactive-paint.svg)
  shows four teal squares. The first three test a new width for an
  inherited pattern, an active mask and a marker in user units
  on a zero-width stroke.
  The clear lower row tests an inherited zero tile width, an empty mask,
  a marker scaled by the stroke and an uninstantiated symbol.

Use the [paired sample commands](#checking-composition-and-hidden-geometry)
with builds of `a62413b` and `c94a862`. Replace the region file and
input list with the following and use `.build/viewports-$revision-`
for the output prefix.

```sh
regions=Tools/Corpus/viewport-regions.json
set -- Samples.bundle/viewport-containers.svg \
  Samples.bundle/viewport-instances.svg Samples.bundle/viewport-inactive-paint.svg
```

All deliberately missing links belong to disabled or unused content.
Check the diagnostic separately from the visible pixels. With `output`
set to the CLI report directory, run this after each `c94a862` comparison.

```sh
python3 - "$regions" "$output-pdf/pdf-scores.json" <<'PY'
import json
import sys
from pathlib import Path

manifest, report = (json.loads(Path(path).read_text()) for path in sys.argv[1:])
rows = report["results"]
assert len(rows) == len(manifest)
assert {row["name"] for row in rows} == set(manifest)
for row in rows:
    assert "error" not in row and row["missingContent"] is False, row
    assert not row["directTransparent"] and not row["pdfTransparent"], row
PY
```

### Checking labels and dash declarations

The [83 checks](label-dash-regions.json) exercise two samples.

* The [dash panel](../../Samples.bundle/dash-declarations.svg) is 152 × 72
  units with a four-unit margin. A quoted custom property contains
  `width:4` as part of a string. The three paths get the same dash pattern
  from stylesheet lengths in em, a reused path and an inherited attribute.
  Each row has eleven eight-unit dashes separated by ten four-unit gaps.
  The 71 checks cover each dash and gap, all four panel margins and
  transparency on both sides.
* The [status label](../../Samples.bundle/transparent-labels.svg) has
  12 checks for the green disk, both checkmark strokes, the letters in
  **Ready** and the clear panel around them. Its zero-opacity group
  contains an unresolved text reference, an unavailable path and
  unsupported foreign content.

Use the [paired sample commands](#checking-composition-and-hidden-geometry)
with builds of `c94a862` and `208f0d4`. Use a fresh output prefix for each
run and replace the region file and input list with the following.

```sh
regions=Tools/Corpus/label-dash-regions.json
set -- Samples.bundle/dash-declarations.svg Samples.bundle/transparent-labels.svg
```

To check the panel dimensions on a transparent SwiftDraw PNG, scan
across y = 40 and down x = 12. Scale the coordinates to the image.
Alpha above 50% should span [4, 156) and [4, 76) respectively in SVG
units. Scan the teal stroke at y = 20, 40 and 60. Each run should start
at x = 16 + 12i for i from 0 through 10 and span eight units.

Check all three native reports for `missingContent` independently of
the visible pixels. Neither sample should report missing content at
`208f0d4`. To test that issues still surface as soon as the alternate
content can paint, use these additional 2× controls.

```sh
labels=.build/status-placements
mkdir -p "$labels"
python3 - "$labels" <<'PY'
from pathlib import Path
import sys

folder = Path(sys.argv[1])
svg = Path("Samples.bundle/transparent-labels.svg").read_text()
target = '<g opacity="0">'
assert svg.count(target) == 1
for name, group in [("zero", target), ("faint", '<g opacity=".001">'), ("visible", "<g>")]:
    (folder / f"{name}.svg").write_text(svg.replace(target, group))
PY
"$pdf_tool" --scale 2 --filter-downsampling 4 --out "$labels-pdf" "$labels"
```

Inspect `pdf-scores.json` even if the tool requests review. At `208f0d4`
only `faint` and `visible` should report missing content. The original
`zero` control should retain its green status and report none.

### Checking the pixel heart

The [21 checks](heart-regions.json) on the [pixel heart](../../Samples.bundle/crisp-heart.svg)
require exact color at every tested pixel. Ten coral regions cross the
joins between cells, cover both shoulders and follow the taper to the tip.
Eleven navy regions check the notch, exterior and steps. The drawing
places 49 cells on an 8.25-unit grid starting at (10.75, 10.75).

Use the [paired sample commands](#checking-composition-and-hidden-geometry)
at 1×, 2× and 3× with the same input on `208f0d4` and `b39a85e`.
Use a fresh output directory for every run. Replace the manifest and file
list with the following.

```sh
regions=Tools/Corpus/heart-regions.json
set -- Samples.bundle/crisp-heart.svg
```

For two additional fitted bitmaps, remap the rectangles while keeping
their color and coverage requirements. Set `revision`, `cli` and
`pdf_tool` for each build. The CLI takes an explicit size. The native
tool reads that size from the manifest. Compare the CLI PNG with the
checked direct image to verify the same pixels on both paths.

```sh
python3 - <<'PY'
import json
from pathlib import Path
import runpy

fit = runpy.run_path("Tools/Corpus/fit-regions.py")["fit"]
fixture = json.loads(Path("Tools/Corpus/heart-regions.json").read_text())["crisp-heart"]
Path(".build").mkdir(exist_ok=True)
for w, h in [(60, 55), (132, 121)]:
    Path(f".build/heart-{w}x{h}.json").write_text(
        json.dumps({"crisp-heart": fit(fixture, [w, h])})
    )
PY

for size in 60x55 132x121; do
  output=".build/heart-$revision-$size"
  regions=".build/heart-$size.json"
  "$cli" Samples.bundle/crisp-heart.svg --format png --size "$size" \
    --scale 1x --output "$output.png"
  "$pdf_tool" --scale 1 --filter-downsampling 4 --regions "$regions" \
    --out "$output-pdf" Samples.bundle/crisp-heart.svg
  cmp "$output.png" "$output-pdf/direct/crisp-heart.png"
done
```

Count every pixel on the three SwiftDraw paths. A clean render uses
only opaque `#ff5363` and `#16334b`. For a geometry check, the eight rows
contain 6, 9, 9, 9, 7, 5, 3 and 1 cells. Center each row and leave a
one-cell gap between the two groups of three in the top row. At bitmap
width `w` the cell edges on both axes are `(10.75 + 8.25 * i) * w / 96`.
For the measured Core Graphics output, round the left and top edges
down and the right and bottom edges up. The union of those rectangles
should be coral, with navy everywhere else. This includes a pixel even
if only a sliver of it lies inside a cell.

To isolate [PDF playback](../../Documentation/NativeRendering.md#pixel-art-and-pdf-playback),
open the same page twice. Draw it into one sRGB bitmap with default
antialiasing and another with `setShouldAntialias(false)`. Compare the
palettes with the [recorded measurements](RESULTS.md#revision-b39a85e).

### Checking curves and translucent cells

The [geometry control](../../Samples.bundle/crisp-geometry.svg) repeats
five marks in a 120 × 48 viewport. Only the upper row inherits `crispEdges`.
[Both rows should match](../../Documentation/NativeRendering.md#pixel-art-and-pdf-playback)
because the marks include curves, an oblique line, a rotated square and
translucent cells.

Use the same fixture with the `b39a85e` and `9a946cb` builds. Set
`revision`, `cli` and `pdf_tool` for each build. The optional
[pixel check](check-crisp-geometry.py) uses Python 3 and ImageMagick 7.
The checker exits with status 1 for any row mismatch. Expect this for
the earlier direct outputs and for 2× PDF replay in both revisions.
Inspect each output separately.

```sh
input=Samples.bundle/crisp-geometry.svg
failed=0
for scale in 1 2 3; do
  output=".build/geometry-$revision-${scale}x"
  "$cli" "$input" --format png --size 120x48 --scale "${scale}x" \
    --output "$output.png" || failed=1
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --out "$output-pdf" "$input" || failed=1
  python3 Tools/Corpus/check-crisp-geometry.py "$output.png" \
    "$output-pdf/direct/crisp-geometry.png" "$output-pdf/pdf/crisp-geometry.png" || failed=1
done
test "$failed" -eq 0
```

The check compares every RGBA pixel within each output. It samples solid
centers, clear white space and all three translucent cells. For the first
four marks it estimates coverage from the green channel as `(255 − G) / 176`
and divides summed coverage by scale squared. The expected areas in SVG
units squared are `π × 9.5²`, `√(19² + 15.1²)`, `15.5²` and `108`. The
quadratic arch covers two thirds of its 18 × 9 bounding rectangle.
Each shape needs partially covered edge pixels. Allow 2% or one square
unit of area error, whichever is larger. The diagonal must form one
connected stroke at 25% coverage, including diagonal neighbors.
See the [measured results](RESULTS.md#revision-9a946cb).

### Checking opacity at fractional edges

The [opacity sample](../../Samples.bundle/opacity-cells.svg) places two
half-opacity rectangles beside another pair using `fill-opacity`, then
overlaps two opaque rectangles inside a half-opacity group. Use the same
sample on `9a946cb` and `aa55743`. Set `revision`, `cli` and `pdf_tool` for
each build. The [alpha check](check-opacity-cells.py) needs Python 3 and
ImageMagick 7. It checks the original transparent PNGs before any
background or blur is applied.

```sh
input=Samples.bundle/opacity-cells.svg
failed=0
for scale in 1 2 3; do
  output=".build/opacity-$revision-${scale}x"
  "$cli" "$input" --format png --size 72x24 --scale "${scale}x" \
    --output "$output.png" || failed=1
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --out "$output-pdf" "$input" || failed=1
  python3 Tools/Corpus/check-opacity-cells.py "$output.png" \
    "$output-pdf/direct/opacity-cells.png" "$output-pdf/pdf/opacity-cells.png" || failed=1
done
test "$failed" -eq 0
```

At 1× and 3× each rectangle covers half of the seam pixel at x = 11.5
and x = 35.5. Each contributes 25% opacity. Compositing the two gives
`1 − 0.75²` or 112 on an 8-bit scale. All other pixels must have alpha 128,
including the overlap from x = 56 to x = 64. At 2× every edge lands
on a pixel boundary, so every pixel must have alpha 128. The checker
returns status 1 for either mismatch. The earlier PDF replay fails at
1× and 3×. See the [pixel counts](RESULTS.md#revision-aa55743) and
[compositing rules](../../Documentation/NativeRendering.md#opacity-and-fractional-edges).

### Checking the filter work limit

Use the [resvg inputs](#external-test-suites) and pass both files
individually so their names match [filter-page.json](filter-page.json).
The [harbor lights](../../Samples.bundle/filter-linear-skew-budget.svg)
should have a darker sRGB blend at the upper join and a lighter linear
RGB blend below. The [skewed merge](https://github.com/linebender/resvg/blob/v0.51.0/crates/resvg/tests/tests/filters/feMerge/complex-transform.svg)
should keep both original squares and their blurred copies. The clear
regions must stay transparent on both backgrounds.

```sh
lights=Samples.bundle/filter-linear-skew-budget.svg
merge=.build/corpus-inputs/resvg/tests/filters/feMerge/complex-transform.svg
checks=Tools/Corpus/filter-page.json
for scale in 1 2 3; do
  "$pdf_tool" --scale "$scale" --regions "$checks" \
    --out ".build/filter-default-$scale" "$lights" "$merge"
  "$pdf_tool" --scale "$scale" --regions "$checks" --filter-downsampling 4 \
    --out ".build/filter-four-$scale" "$lights" "$merge"
done
```

Both native previews use a 200 × 200 viewport. The browser comparison
uses a 150 × 150 viewport for the square sample with only a `viewBox`.
The [combined manifests](#running-all-sample-checks-together) apply
the ¾ adjustment only to the CLI viewport and rectangles. Colour and
coverage limits stay the same. To repeat the earlier 257 CLI checks
use the 245 samples from `e67ff0e` and the matching legacy manifest.

```sh
snapshot=.build/inputs-e67ff0e
mkdir -p "$snapshot"
git archive e67ff0e Samples.bundle | tar -xf - -C "$snapshot"
"$diff_tool" compare --base 0.31.0 --head e67ff0e --resvg --scale 2 --jobs 1 \
  --out .build/samples-e67ff0e "$snapshot/Samples.bundle"
"$diff_tool" check .build/legacy-cli-sample-regions.json .build/samples-e67ff0e
```

The comparison exits with status 1 for the [eight flagged cases](RESULTS.md#revision-e67ff0e).
Run the saved-image checks even when it requests review.

### Checking reference and label diagnostics

[Generate 26 small drawings](diagnostic-controls.py) in a new directory.
These cases have a 100 × 60 viewport. The [results](RESULTS.md#revision-6a6c294)
track missing content alongside the bitmap and PDF checks. A clear area
must match both white and black backgrounds.

```sh
controls=.build/diagnostic-controls
python3 Tools/Corpus/diagnostic-controls.py "$controls"
"$pdf_tool" --scale 2 --filter-downsampling 4 --regions "$controls/regions.json" \
  --out "$controls/native" "$controls/svg"
```

Expect status 1 because several inputs deliberately omit content.
Check `native/pdf-scores.json` for the names and `native/checks.json`
for the 133 checks per path. The [control table](Replay/controls-6a6c294.tsv)
records which cases should be blank or incomplete. For an independent
CLI rendering of a single control, use the same dimensions.

```sh
.build/release/swiftdrawcli "$controls/svg/filter-meet.svg" \
  --format png --size 100x60 --scale 2x --output "$controls/meet.png"
```

### Checking visible text inside hidden groups

The [visibility manifest](visibility-regions.json) checks five glyphs
between two clear regions in each row of
[text-visibility.svg](../../Samples.bundle/text-visibility.svg). To
rerun the [visibility comparison](RESULTS.md#revision-9dc19d8) with a
saved release binary, set `cli` to its path and `revision` to its short
commit hash. Set `$pdf_tool` to the PDF tool built at that revision.
Keep the new sample, manifest and `$diff_tool` fixed for both runs.

```sh
drawing=Samples.bundle/text-visibility.svg
regions=Tools/Corpus/visibility-regions.json
for scale in 1 2 3; do
  output=".build/visibility-$revision-$scale"
  "$diff_tool" report --swiftdraw-path "$cli" --resvg --no-cache --jobs 1 \
    --scale "$scale" --out "$output" "$drawing"
  "$diff_tool" check "$regions" "$output"
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --regions "$regions" --out "$output-pdf" "$drawing"
done
```

The [full sample run](#running-all-sample-checks-together) includes
these 28 checks. Both legacy manifests omit them.

### Checking font families

The [font controls](font-controls.py) place the same label in 19 drawings.
Fourteen requests vary the spelling, quoting or availability of a family.
The five reference labels use Helvetica (`plain`), the generic serif
(`generic`), Courier (`installed`), a local Courier Bold face (`local`)
and the existing Silkscreen WOFF2 (`embedded`).

Generate the inputs once. Set `cli` and `pdf_tool` to the two release
binaries for a revision and `revision` to its short hash.

```sh
fonts=.build/font-controls
script=Tools/Corpus/font-controls.py
python3 "$script" generate "$fonts"
for scale in 1 2 3; do
  out="$fonts/$revision-$scale"
  "$diff_tool" report --swiftdraw-path "$cli" --resvg --no-cache --jobs 1 \
    --scale "$scale" --out "$out" "$fonts/svg"
  "$diff_tool" check "$fonts/regions.json" "$out"
  python3 "$script" check "$out" swiftdraw
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 \
    --regions "$fonts/regions.json" --out "$out-pdf" "$fonts/svg"
  python3 "$script" check "$out-pdf" direct pdf
done
```

The region checks cover label ink, margins and transparency. The
second check compares each variant's PNG bytes to the reference labels
from the same renderer, revision and scale. It exits with status 1 if
two references have identical PNGs or a variant fails to match exactly.
Use `webkit` or `resvg` as the role to inspect those engines separately.
The [recorded comparison](RESULTS.md#revision-c156ca7) ran the independent
engines at 2× only.

### Checking active filter images and text references

The [additional generator](visibility-controls.py) creates 21 drawings
at 100 × 60. Run the [26 original controls](#checking-reference-and-label-diagnostics)
unchanged alongside these. Both generators require a new output directory.

```sh
extra=.build/visibility-controls
python3 Tools/Corpus/visibility-controls.py "$extra"
"$pdf_tool" --scale 2 --filter-downsampling 4 --regions "$extra/regions.json" \
  --out "$extra/native-$revision" "$extra/svg"
```

The [control table](Replay/controls-9dc19d8.tsv) records expected
diagnostics and blank images. The intentionally missing content gives
the native command status 1. Count 68 checks per path here and 133 in
the earlier set. The following CLI run uses both sets without sending
missing or external references to independent renderers.

```sh
controls=.build/diagnostic-controls
for dataset in "$controls" "$extra"; do
  out="$dataset/cli-$revision"
  python3 - "$dataset" "$out" "$cli" <<'PY'
import json
import subprocess
import sys
from pathlib import Path

dataset, out, cli = map(Path, sys.argv[1:])
images = out / "swiftdraw"
images.mkdir(parents=True)
results = []
for source in sorted((dataset / "svg").glob("*.svg")):
    subprocess.run([cli, source, "--format", "png", "--size", "100x60", "--scale", "2x",
                    "--output", images / (source.stem + ".png")], check=True)
    results.append({"name": source.stem})
(out / "scores.json").write_text(json.dumps({"scale": 2, "results": results}))
PY
  "$diff_tool" check "$dataset/regions.json" "$out"
done
```

For fresh, independent reference images use these nine self-contained
controls. The region check uses a subset of the same manifest. Inspect the
reference columns separately because both engines render on white.

```sh
output="$extra/references-$revision"
"$diff_tool" report --swiftdraw-path "$cli" --resvg --no-cache --jobs 1 \
  --scale 2 --out "$output" "$extra/svg/filter-image-local.svg" \
  "$extra/svg/visibility-css.svg" "$extra/svg/visibility-nested.svg" \
  "$extra/svg/visibility-path.svg" "$extra/svg/visibility-clip.svg" \
  "$extra/svg/visibility-plain.svg" "$extra/svg/visibility-inherited.svg" \
  "$extra/svg/visibility-zero-opacity.svg" "$extra/svg/visibility-display-none.svg"
python3 - "$extra" "$output" <<'PY'
import json
import sys
from pathlib import Path

extra, output = map(Path, sys.argv[1:])
regions = json.loads((extra / "regions.json").read_text())
names = {row["name"] for row in json.loads((output / "scores.json").read_text())["results"]}
assert len(names) == 9
(output / "regions.json").write_text(json.dumps({k: regions[k] for k in sorted(names)}))
PY
"$diff_tool" check "$output/regions.json" "$output"
```

## Fixture provenance

* [generate-diagrams.py](generate-diagrams.py) contains the original source
  graphs and SHA-256 pins for each exporter. The three versions of
  [Mermaid](https://github.com/mermaid-js/mermaid) render one graph using HTML
  labels. [draw.io 32.8.3](https://github.com/jgraph/drawio/tree/v32.8.3)
  exports the gateway diagram through its browser API. [Viz.js](https://viz-js.com/)
  3.32.0 runs Graphviz 16.1.3 on the scheduler DOT graph.
  [Excalidraw](https://github.com/excalidraw/excalidraw) 0.17.6 draws the
  seeded sketch. These are original drawings. The generator normalizes line
  endings, removes trailing whitespace and unused network font declarations
  in the sketch and assigns a deterministic draw.io selector. See the
  [Mermaid](Notices/Mermaid-MIT.txt) and [Excalidraw](Notices/Excalidraw-MIT.txt)
  notices. The exporters themselves are not bundled.
* [Shields](https://github.com/badges/shields) generated four README badges
  using its static API, distributed here under the [MIT license](Notices/Shields-MIT.txt).
  The original requests were [flat](https://img.shields.io/badge/docs-stable-1769aa),
  [flat-square](https://img.shields.io/badge/coverage-98%25-26823D?style=flat-square),
  [plastic](https://img.shields.io/badge/test-verified-blue?style=plastic)
  and [for-the-badge](https://img.shields.io/badge/platform-iOS-6343a8?style=for-the-badge).
  The repository preserves the resulting bytes in case the service changes.
  The [GitHub Actions workflow badge](#github-actions-workflow-badge)
  has its own optional download and checks.
* [The clock icon](Fixtures/icons/figma-clock.svg) is an unchanged Figma export
  by [Bitcoin Design contributors](https://github.com/BitcoinDesign/Bitcoin-Icons/tree/bd5a9b0334073d4bb8899effeb06bcc400127700)
  from [svg/outline/clock.svg](https://github.com/BitcoinDesign/Bitcoin-Icons/blob/bd5a9b0334073d4bb8899effeb06bcc400127700/svg/outline/clock.svg),
  under its [MIT license](Notices/Bitcoin-Icons-MIT.txt).
  The upstream [license index](https://github.com/BitcoinDesign/Bitcoin-Icons/blob/bd5a9b0334073d4bb8899effeb06bcc400127700/LICENSE)
  directs this icon to [LICENSE-MIT](https://github.com/BitcoinDesign/Bitcoin-Icons/blob/bd5a9b0334073d4bb8899effeb06bcc400127700/LICENSE-MIT).
  Both the icon and the notice match those files byte for byte.

Regenerating diagrams is optional and requires a network connection, Python 3,
curl and Chrome. Run `python3 Tools/Corpus/generate-diagrams.py`. Set `CHROME`
to an alternate executable if needed. Downloads are checked before execution
in a fresh headless profile with page network access blocked. The committed
exports use Chrome 159 on macOS. Browser and font versions affect geometry,
so inspect any regenerated files before committing them.

## Checking labels and other small features

After rendering, run the separate region checks even if the comparison found
regressions. Repeat with `--scale 1` and `--scale 3` in separate output folders
to catch rounding and sampling differences.

```sh
"$diff_tool" check Tools/Corpus/regions.json .build/corpus-2x
```

`check` reads the report PNGs without starting any renderer or changing the
existing scores. `checks.json` records the expected regions, observed coverage
and pass/fail state for every image, including the base revision and reference
engines when present. Exit 0 means all candidate checks passed, including
both drawing paths in a native PDF report. Exit 1 indicates
a candidate failure, including missing images and incorrect dimensions. Exit 2
indicates an invalid manifest, incompatible report or other tool error.

[regions.json](regions.json) maps relative image names without `.svg` to
the expected size in points and an array of checks. Each rectangle is
`[x, y, width, height]` in points, measured from the top left. At the report's
pixel scale, the percentage of pixels within `tolerance` of the specified
`#RRGGBB` color in **each** sRGB channel must fall inside the inclusive
`coverage` range. By default each check composites the image onto white.
Set `"matte": "black"` to measure the resulting color over black, including
white details and clear gaps that look the same over white. A pair of checks
over both backgrounds can detect unintended changes in opacity.
The WebKit tool and the resvg CLI render on white. Their PNGs cannot
tell a white mark from a transparent gap. Interpret black-background
checks on the native PNGs, which preserve alpha.

Candidate dimensions must match exactly. The resvg CLI can round a fractional
size one pixel short, or two pixels short at 3×. The tool records the original
pixel size in that case and pads with the selected background. To bound
decoding, the tool accepts images up to 4096 pixels per side.

Use narrow regions isolated from other marks. The edge-label checks avoid
the line through the middle, and the arrowhead checks sample the wing beyond
the shaft. Coverage upper bounds reject blank backgrounds incorrectly filled
with the expected text color. These are visibility and position checks.
They cannot tell if labels are spelled correctly or whether type shaping and
kerning are exact. Review the images when a renderer disagrees.

## Spaces before a path

The [three-row example](../../Samples.bundle/textpath-separator.svg)
compares a collapsed space, one preserved space and no space between
straight and curved labels. Keep the source indentation intact. In
Helvetica, the first two HUB labels start about ten units left of the
third. All three Gate 3 labels should stay centered on their curves.
[Ten checks](path-space-regions.json) inspect both edges of the straight
labels and look for green lettering on each path. Even a blank direct
drawing and a blank replay can have identical scores.

```sh
for scale in 1 2 3; do
  source=Samples.bundle/textpath-separator.svg
  manifest=Tools/Corpus/path-space-regions.json
  out=".build/path-space-${scale}x"
  "$diff_tool" --resvg --scale "$scale" --jobs 1 --out "$out" "$source"
  "$diff_tool" check "$manifest" "$out"
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 --regions "$manifest" --out "$out-pdf" "$source"
done
```

## Text and label samples

Use [sample-regions.json](sample-regions.json) to verify the ten
[SwiftDraw samples](../../Samples.bundle) that exercise XHTML labels, color
glyphs, bidirectional text, regional glyphs, vertical layouts and text on paths.
When resvg and WebKit disagree on text, the comparison's default text
verdict follows resvg. These 109 checks independently
measure the requested layout on each renderer. They can also be applied to the
complete `Samples.bundle` report.

```sh
for scale in 1 2 3; do
  output=".build/text-samples-${scale}x"
  "$diff_tool" --resvg --scale "$scale" --jobs 1 --out "$output" \
    Samples.bundle/foreign-object-flex.svg \
    Samples.bundle/text-bidi.svg \
    Samples.bundle/text-bidi-styles.svg \
    Samples.bundle/text-closed-path.svg \
    Samples.bundle/text-color-glyphs.svg \
    Samples.bundle/text-language.svg \
    Samples.bundle/text-writing-direction.svg \
    Samples.bundle/text-vertical.svg \
    Samples.bundle/text-vertical-path.svg \
    Samples.bundle/textpath-length.svg
  "$diff_tool" check Tools/Corpus/sample-regions.json "$output"
done
```

* The two labels should each have a bold heading and a second line of text.
  The plain SVG fallback instead produces a single line in black. The checks
  measure colored ink on both lines and the clear gap between them, away from
  the descender in “Upload”.
* The globe, compass and sailboat should each include multiple colors.
  Clear margins help detect rows of missing-glyph boxes, which could otherwise
  satisfy a simple dark-pixel check.
* The default mixed-direction row starts with “23” and ends with “km”.
  The right-to-left row starts visually with “km”. The override reads
  “321 CBA” from left to right. Check the red bet second from the right
  and the fitted word between the two guides.
* In the styled distance labels, compare the bold red “23” and green “km”
  with the plain row above each pair. From left to right, the default order
  is “23”, Hebrew, “km”. The RTL order is “km”, “23”, Hebrew. The checks
  also look for misplaced red and green ink where the Hebrew word belongs.
* On the two circular paths, look for “NORTHERN SKY” across the top of
  the first circle and “SOUTHERN SKY” inside the second at the bottom.
  Each label should cross its midpoint. Check both halves separately.
* The three language rows repeat the same characters. The checks sample
  the diagonal in 刃, the top of 骨 and its curved lower stroke. These
  particular stroke locations depend on the installed CJK fonts. Review
  the glyphs when testing on a system with a different font collection.
* The Arabic and Hebrew labels should sit on opposite sides of the axis. The
  centered mixed-direction label should have “km” on the left. The two
  left-to-right overrides have distinct anchors. Inspect the letter forms and
  the reading order in addition to the measured positions.
* The vertical columns mix CJK glyphs, corner brackets, a sideways “Tokyo”,
  a globe and upright Latin letters. Check all three letters and the gap
  between “B” and “C” to spot unwanted rotation or overlapping cells.
  The blank regions around Tokyo and the globe catch rows of missing-glyph
  boxes that can otherwise pass the two ink-coverage checks.
* The vertical path label should be centered on the curve. Each entrance
  below it has two upright characters and a sideways English translation.
  Check both scripts at all three absolute column positions.
* Both curved labels specify a length of 250 user units. The first adjusts
  character spacing and glyph width. The second adjusts spacing alone. Check
  the placement of each end, the gap between words and the width of each
  lowercase “l” to tell the two modes apart.

## Additional offline inputs

[Reader.md](Reader.md) is a short original Markdown document that links to
the same images using ordinary, reference-style and HTML image syntax.
The art in `publication`, `text` and `visual` is original to this corpus and
covered by the repository license. Two SVGs embed resources from SwiftDraw
0.31.0 with the following provenance.

* [embedded-font.svg](Fixtures/text/embedded-font.svg) embeds the unchanged
  [Silkscreen WOFF2 fixture](../../SwiftDraw/Tests/Test.bundle/Silkscreen-Regular.woff2)
  under the [SIL Open Font License](Notices/Silkscreen-OFL.txt) from
  [the Silkscreen project](https://github.com/google/fonts/blob/main/ofl/silkscreen/OFL.txt).
  The mint row should use a pixel face and extend farther right than the white row.
  The [script metrics sample](../../Samples.bundle/text-script-metrics.svg)
  embeds the same 3,748 bytes. Its parent and child script offsets can be
  checked against the adjacent [position controls](Review/Positions.md).
* [raster.svg](Fixtures/visual/raster.svg) reuses the 16×16 pixel PNG in
  [LayerTree.FilterImageTests.swift](../../SwiftDraw/Tests/LayerTree/LayerTree.FilterImageTests.swift).
  The first copy stays square, the other stretches to twice its width.

The shape tests include transformed clip paths, group versus fill opacity,
pattern fills, a multi-stage filter, luminance masking, fragment references,
CSS inheritance and nested [viewports](https://www.w3.org/TR/SVG2/coords.html#PreserveAspectRatioAttribute).
Check the two right-aligned labels, each emoji, each side of the anchor guide,
the exponent and both limits of the integral separately. The draw.io heading
checks use the extra ink in bold text to distinguish it from the plain SVG
fallback. A missing filter shadow can easily be overlooked when inspecting a
transparent PNG against a dark background, so the Mermaid 12 shadow has its
own region too.

## External test suites

The optional [fetcher](fetch.py) uses Python 3 and curl. It verifies each
input against a pinned SHA-256 and writes new inputs under the ignored
`.build` directory. It never updates or runs any third-party code. Keep
`.build/corpus-downloads` to reproduce the same files without network access,
for example with `python3 Tools/Corpus/fetch.py --offline --output .build/offline`.
The output path must be new.

```sh
python3 Tools/Corpus/fetch.py
suites=.build/corpus-inputs
"$diff_tool" --resvg --jobs 1 --scale 2 --out .build/field-2x "$suites/field"
"$diff_tool" check Tools/Corpus/field-regions.json .build/field-2x
"$diff_tool" --resvg --jobs 1 --scale 2 --out .build/w3c-2x "$suites/w3c/svg"
"$diff_tool" check Tools/Corpus/w3c-regions.json .build/w3c-2x
"$diff_tool" --resvg --resvg-png sibling --jobs 1 --scale 2 --out .build/resvg-2x "$suites/resvg/tests"
"$diff_tool" check Tools/Corpus/resvg-regions.json .build/resvg-2x
```

The same commands accept `compare --base 0.31.0` after the executable name
to score two revisions. To repeat only the 12 resvg cases with explicit
checks, change `resvg/tests` to `resvg/selected`. Older builds may request
activation of downloadable macOS fonts in `text-fonts-01-t`. The comparison
uses the system’s existing fonts. Count a blocked render as a failure.

* [resvg 0.51.0](https://github.com/linebender/resvg/tree/v0.51.0/crates/resvg/tests)
  contributes 1,820 regression inputs. The download includes its MIT and
  Apache licenses, font licenses, resources and reference PNGs. These PNGs
  capture resvg's output. Use `--resvg-png sibling` with `--resvg` to fall back
  to the CLI for text, size mismatches and missing PNGs. The JSON reports
  identify the reference used. Installed font differences affect comparisons.
* The [W3C SVG 1.1 second edition test suite](https://www.w3.org/Graphics/SVG/Test/Overview.html)
  supplies 41 static cases selected from the
  [August 2011 archive](https://www.w3.org/Graphics/SVG/Test/20110816/archives/W3C_SVG_11_TestSuite.tar.gz).
  The original SVGs, PNGs, linked resources and copyright notice remain
  unmodified. Each test includes its own expected behavior. Use
  `w3c/png` for visual inspection. Some reference images use external raster
  files or SVG fonts that a renderer in image mode can omit. For example,
  the W3C image for `struct-symbol-01-b` includes a photograph even when
  WebKit's image rendering omits it. Its region checks cover the four colored
  quadrants generated by the symbol. This selection cannot certify conformance.
* The field set includes an Inkscape
  [architecture diagram](https://github.com/lowRISC/ibex/blob/9e035cd6f950fd7481bffec9ddc61727295c1fdf/doc/03_reference/images/blockdiagram.svg)
  from lowRISC's Ibex (Apache 2.0) and two linked Markdown chapters from
  *Dive into Deep Learning* by Zhang, Lipton, Li and Smola (CC BY-SA 4.0).
  [Calculus](https://github.com/d2l-ai/d2l-en/blob/23d7a5aecceee57d1292c56e90cce307f183bb0a/chapter_preliminaries/calculus.md)
  illustrates polygons inscribed in circles.
  [Sequences](https://github.com/d2l-ai/d2l-en/blob/23d7a5aecceee57d1292c56e90cce307f183bb0a/chapter_recurrent-neural-networks/sequence.md)
  includes a model with outlined labels, subscripts and small arrowheads.
  The script preserves relative paths, both projects' licenses and
  the [Ibex attribution notice](https://github.com/lowRISC/ibex/blob/9e035cd6f950fd7481bffec9ddc61727295c1fdf/NOTICE).

To review one project, use `--project` with its repository name.
The paths below `field/` match a full download. For example, this
fetches the Ibex drawing and its two notices without fetching
the other suites, then verifies that the cached copies work offline.
If you downloaded the drawing with an older version of this script,
run the first command once to add the attribution notice to the cache.

```sh
python3 -B Tools/Corpus/fetch.py --project lowRISC/ibex --output .build/ibex
python3 -B Tools/Corpus/fetch.py --project lowRISC/ibex --offline --output .build/ibex-repeat
diff -r .build/ibex .build/ibex-repeat
```

Use `--project d2l-ai/d2l-en` for the two Markdown chapters and their
linked files. Use a fresh output directory for each command.

### GitHub Actions workflow badge

The [upstream README](https://github.com/swhitty/SwiftDraw/blob/9bbffd243ebefb45c943468150375564e4e203a5/README.md#L1)
links to a [GitHub Actions badge](https://github.com/swhitty/SwiftDraw/actions/workflows/build.yml/badge.svg).
GitHub generates the SVG from the workflow name and current status.
On 15 December 2026 the `build - passing` image measured 104 × 20
and contained 2,273 bytes. Its SHA-256 was
`052bc9eaea1744e860f382f618f1146be38e27dfd499bb29c253bcd1827fad60`.

The explicit `--workflow-badge` download keeps GitHub's original SVG
and a source notice in a separate local directory. SwiftDraw grants
no license to the artwork. See GitHub's [status badge documentation](https://docs.github.com/en/actions/how-tos/monitor-workflows/add-a-status-badge)
and [logo guidance](https://brand.github.com/foundations/logo).
Keep the downloaded artwork and rendered copies out of Git.

The fetcher verifies the digest on every use. If the status or template
changes, a fresh download will fail with both digests and leave the
output uncreated. Repeat from a previously verified cache with
`--offline`. The default suites and the four offline Shields examples
remain available independently.

```sh
badge=.build/corpus-workflow-badge
python3 -B Tools/Corpus/fetch.py --workflow-badge
python3 -B Tools/Corpus/fetch.py --workflow-badge --offline --output "$badge-repeat"
diff -r "$badge" "$badge-repeat"
regions=Tools/Corpus/workflow-regions.json
for scale in 1 2 3; do
  out=".build/workflow-${scale}x"
  "$diff_tool" compare --base 0.31.0 --head 987b005 --jobs 1 --resvg --scale "$scale" --out "$out" "$badge"
  "$diff_tool" check "$regions" "$out"
  "$pdf_tool" --scale "$scale" --regions "$regions" --out "$out-pdf" "$badge"
done
```

The [seven checks](workflow-regions.json) measure the GitHub mark, the
workflow and result labels, and the top and bottom of each gradient.
The result label and green background share a translated group. Each
label uses a dark shadow one unit below the white letters. A shadow
alone cannot pass the corresponding white text check. The two color
ranges on each background are disjoint so a solid fill also fails.

On macOS 27.2.1 all seven checks passed at each scale on 0.31.0,
`987b005`, WebKit 22625.2.8.11.9, resvg 0.51.0, the direct draw and
the replayed PDF. The SwiftDraw CLI produced identical pixels before
and after the fork. The comparison tool's default blur gave zero
difference above threshold. A second check without blur found these
pixel counts where any RGB channel differed from `987b005` by more
than 32 on white.

| Scale | Pixels | WebKit | resvg | PDF replay |
| --- | ---: | ---: | ---: | ---: |
| 1× | 2,080 | 96 | 0 | 0 |
| 2× | 8,320 | 255 | 0 | 0 |
| 3× | 18,720 | 239 | 6 | 0 |

All six resvg differences and all but nine WebKit differences fell
inside the two label rectangles. The other nine were on the rounded
corners at 1×. Both labels were readable. PDF replay differed from
the direct draw by at most two levels per channel.

### Worked example from SVG 2

Use `--specification` to fetch only the
[PreserveAspectRatio example in §8.7](https://www.w3.org/TR/2026/CR-SVG2-20261006/coords.html#ExamplePreserveAspectRatio)
of the 6 October 2026 [SVG 2 snapshot](https://www.w3.org/TR/2026/CR-SVG2-20261006/).
Its results are separate from the SVG 1.1 tests and all earlier totals.
The [original SVG](https://www.w3.org/TR/2026/CR-SVG2-20261006/images/coords/PreserveAspectRatio.svg)
stays byte-for-byte unchanged in the local output directory.

Copyright © 2026 World Wide Web Consortium. Keep `NOTICE.html` with the
downloaded example. It contains the
[W3C short notice](https://www.w3.org/Consortium/Legal/2023/copyright-software-short-notice.html)
with the example's title, URL and year, and the full
[W3C Software and Document License](https://www.w3.org/copyright/software-license-2023/).
The fetcher pins the SVG bytes and both notices independently. The notice
hashes exclude the web pages' navigation and footers.

```sh
python3 -B Tools/Corpus/fetch.py --specification
spec=.build/corpus-specification
regions=Tools/Corpus/specification-regions.json
for scale in 1 2 3; do
  output=".build/specification-${scale}x"
  "$diff_tool" --resvg --jobs 1 --scale "$scale" --out "$output" "$spec"
  "$diff_tool" check "$regions" "$output"
  "$pdf_tool" --scale "$scale" --filter-downsampling 4 --regions "$regions" \
    --out "$output-pdf" "$spec"
done
```

The [34 checks](specification-regions.json) use the authored 450 × 300
viewport. The source face spans 30 × 40 units. For `meet` it scales to
22.5 × 30 inside a 50 × 30 frame and to 30 × 40 inside a 30 × 60 frame.
The gaps reveal whether each face aligns at the start, middle or end.
For `slice` the same frames crop a 50 × 66⅔ or 45 × 60 face. Check the
visible cheeks, forehead and chin as well as the clear space outside
the clips. The source label, each eye, the smile and an empty frame have
their own checks.

At `c156ca7` all 34 checks passed at 1×, 2× and 3× in SwiftDraw's CLI,
Core Graphics bitmap, PDF replay, WebKit and resvg. Geometry alone
doesn't explain the whole-image scores. The original stylesheet uses
`font-size: 9` without a length unit. WebKit drew larger labels.

| Scale | SwiftDraw vs WebKit | SwiftDraw vs resvg | With explicit px vs WebKit |
| --- | ---: | ---: | ---: |
| 1× | 22.44% | 0.00% | 0.00% |
| 2× | 21.27% | 0.00% | 0.00% |
| 3× | 20.93% | 0.00% | 0.00% |

To isolate the font size, duplicate the downloaded folder, mark the
copy as modified in its notice, and change only `font-size: 9;` to
`font-size: 9px;` in the copy. Rerun the same scale loop on the copy,
using fresh output paths. In this control the SwiftDraw and resvg PNGs
each matched their respective originals byte for byte. Only WebKit's
PNGs changed. Keep the original as the reference. In a CSS declaration
[a nonzero length normally needs a unit](https://www.w3.org/TR/css-values-4/#lengths).
SwiftDraw accepts this unitless value as an authoring convention.

### Checking the fitted Ibex drawing

Run the [field inputs](#external-test-suites) with the original
manifest first. The 3,072 × 2,118 Ibex request exceeds both the edge
and pixel limits. Expect status 1 and 17 unavailable checks per path.

```sh
regions=Tools/Corpus/field-regions.json
"$pdf_tool" --scale 3 --filter-downsampling 4 --regions "$regions" \
  --out .build/pdf-field-3x "$suites/field"
```

For a separate check, render the file alone without a fixed viewport.
[Map its original regions](fit-regions.py) onto the existing fitted
images. The mapper rounds the two edges of each axis independently to
the nearest point, rounding ties up. It keeps the original color, matte,
tolerance and coverage interval. A rectangle that collapses during
rounding fails the mapping.

```sh
name=lowRISC/ibex/doc/03_reference/images/blockdiagram
fitted=.build/pdf-ibex-fitted
"$pdf_tool" --scale 3 --filter-downsampling 4 --out "$fitted" "$suites/field/$name.svg"
python3 Tools/Corpus/fit-regions.py "$regions" "$name" "$fitted" "$fitted/regions.json"
"$diff_tool" check "$fitted/regions.json" "$fitted"
```

### Comparing separate runs

[compare-runs.py](compare-runs.py) compares two saved `scores.json`
directories made with both references. It requires identical SVG inputs,
reference PNGs, dimensions, engine versions, smoothing, thresholds and
resolution. A missing `channelThreshold` means 32 in historical reports.
For a [pale fill comparison](#checking-pale-fills), pass
`--channel-threshold 8` to **both** report commands. Thresholds 8 and 32
use different cutoffs for detecting ink and scoring differences.

Keep the original report folders intact. The script rejects duplicate
JSON fields or case names and checks score availability against the saved
references and render errors. It uses the recorded scores without
rescoring PNGs. Run `python3 Tools/Corpus/test_compare_runs.py` to exercise
these checks offline. Set a new path for the optional TSV output. The
following commands reproduce the comparison at [d4ec609](RESULTS.md#revision-d4ec609).

```sh
inputs=.build/corpus-inputs/resvg/tests
for revision in 0.31.0 d4ec609; do
  "$diff_tool" report --head "$revision" --resvg --resvg-png sibling \
    --jobs 1 --scale 2 --out ".build/resvg-$revision" "$inputs"
done
python3 Tools/Corpus/compare-runs.py .build/resvg-0.31.0 .build/resvg-d4ec609 \
  --out .build/review.tsv
```

For [the integrated run](RESULTS.md#revision-8ba0bbe) in the same environment,
reuse the baseline just created. Give the new report and TSV their own paths.

```sh
"$diff_tool" report --head 8ba0bbe --resvg --resvg-png sibling \
  --jobs 1 --scale 2 --out .build/resvg-8ba0bbe "$inputs"
python3 Tools/Corpus/compare-runs.py .build/resvg-0.31.0 .build/resvg-8ba0bbe \
  --out .build/review-8ba0bbe.tsv
```

The [saved TSV](resvg-d4ec609.tsv) includes all cases in which the two
references agreed and the baseline missed both, any candidate outside
both tolerances, absent output, incomplete references and increases
flagged for review. A match means less than 1% difference against either
renderer. When SwiftDraw differs from both, the table distinguishes
agreement of the two references from three distinct results. A row with
one reference can still count as a match against that reference. A dash
in a numeric column means no score was available. `no reference` means
SwiftDraw produced an image but neither reference could be scored.
`no output` means SwiftDraw failed. Percentages are rounded after
classification.

The `farther` flag identifies moves away from either reference by more
than 0.5 percentage points without a corresponding improvement of more
than 0.5 points against the other. This treats the two renderers equally
for all images including text. Use the ordinary `compare` command when
applying the tool's default text policy.

### Inspecting disagreements

Five of the external images have their own [23 targeted checks](review-regions.json).
The fetcher copies them to `resvg/review`. These probes are separate from
the 28 checks in `resvg-regions.json`. Use separate reports or
[combine the two manifests](#running-all-sample-checks-together) since
each check invocation replaces `checks.json`.

```sh
for scale in 1 2 3; do
  output=".build/review-${scale}x"
  "$diff_tool" report --head d4ec609 --resvg --jobs 1 --scale "$scale" \
    --out "$output" .build/corpus-inputs/resvg/review
  "$diff_tool" check Tools/Corpus/review-regions.json "$output"
done
```

The probes check both authored endpoints of a single arc, the clear
area beside the subdivision, the side of a text path, the label following
overflowing text and two decorated labels. The checks do not assume
the two references implement every SVG 2 feature.

## Large and malformed inputs

[stress.py](stress.py) generates about 72 MiB of deterministic inputs in a
new directory. With `--check` it exercises the current fork's local CLI, one
file at a time, at 960×540 pixels. A crash, a 30-second timeout, an incorrect
output size, an unexpected acceptance or a rejected valid file fails the run.

```sh
swift build -c release -j 2 --product swiftdrawcli
python3 Tools/Corpus/stress.py .build/corpus-stress --check .build/release/swiftdrawcli
"$diff_tool" --resvg --jobs 1 --scale 1 --out .build/stress-1x .build/corpus-stress/render
```

Only the `render` subdirectory is suitable for visual comparison. It includes
2,160 icon instances, 2,496 interior markers, 120,000 waveform segments, a
5,184-cell styled heat map, 72 masked tiles and ten linked gradients.
The `over-limit` cases exceed the fork's default document budget with 108,000
elements or more than 65 MiB of metadata. The `malformed` cases test truncated
input, mismatched tags and an unescaped ampersand. These five inputs must
produce the CLI's error exit code (70) without an image. Applications using
stricter resource limits may reject additional workloads.
