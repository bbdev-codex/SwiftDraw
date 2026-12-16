# What changed at 2×

The [nested rendering study](../RESULTS.md#revision-fde96e2) compares
an image inside a chart with its fixed geometry control, and revisits
the bitmap and PDF paths across 2,948 rendered pairs.

The [CSS comparison](CSS/) shows why a match with resvg and a faithful PDF
replay still missed entire charts. It compares the four originals with
their fixed-color controls and checks the expected ink directly.

The [length checks](Lengths/) show how seven arrows lost their shafts
even though the tips survived. They also explain a mixed verdict for
nine bars whose areas can be checked from the source.

The [Mermaid comparison](Mermaid/) shows how a perfect match between
two renderers hid seven missing labels. It follows the same diagram
through three exporters and both direct drawing and PDF playback.

For runs with 259 to 270 samples see [comparison at two thresholds](Thresholds.md).
It includes individual scores and links the review flags to the affected shapes and labels.
The [connector review](Context.md) includes a separate set of checks for marker
direction and paint inside `use` and `marker` elements.
The [position checks](Positions.md) compare the same lettering and thin
rules drawn with different SVG constructs in adjacent rows and panels.
The [Gateway controls](Positions.md#a-name-above-a-port-number) check the
presence and position of each label in a flex column.
The [path label and legend](Positions.md#a-clip-and-a-mask-on-a-curved-label)
also check for stray colors, leaked letters and reversed keys.
The [type samples](Positions.md#parent-fonts-and-nested-lengths)
compare individual powers, subscripts and fitted spans to controls
in the same image. These examples also show when both reference scores
can get worse as the placement improves.

These are the unmodified PNGs from a direct comparison of [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [the fork at 024aff1](https://github.com/bbdev-codex/SwiftDraw/tree/024aff191f410f1f5f31ed6d1d12ee29ef0990c1).
Every example below was authored for this fork and is included under the [project license](../../../LICENSE.txt).
All four renderers used the same input. Select an image to inspect its pixels.

The [complete numerical record](comparison.json) covers 242 SVGs in the sample bundle.
One is deliberately invalid. Of 241 rendered examples, 193 at baseline and 224 here
differed by less than 1% from at least one reference. We use WebKit 22625.2.8.11.9 with font smoothing
off and resvg 0.51.0 on macOS 27.2.1. An unchanged score can conceal a missing label.
Use the [region checks](../README.md) and examine the authored document alongside these images.

## How to reproduce this comparison

In a clean checkout at the recorded revision, install resvg 0.51.0 and build the developer
[comparison package](../../swiftdraw-diff). From the repository root run

```sh
swift build -c release --package-path Tools/swiftdraw-diff -j 1
Tools/swiftdraw-diff/.build/release/swiftdraw-diff compare \
  --base 0.31.0 --head HEAD --jobs 1 --resvg --scale 2 Samples.bundle
```

The tool flags eight increases at its 0.5 percentage point tolerance. It judges
text against resvg alone. Five text scores improve against WebKit while moving away
from resvg, including [the color glyph example](../../../Samples.bundle/text-color-glyphs.svg).
For that case check the [font and glyph notes](../../../Documentation/SVGText.md)
and the measurements in the JSON. System emoji renders are omitted from this archive.

Inspect the remaining three flags against [SVG 2 text layout](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm),
[closed path wrapping](https://www.w3.org/TR/SVG2/text.html#TextPathLayoutRules)
and [gradient error handling](https://www.w3.org/TR/SVG2/pservers.html#RadialGradientElement).
The [gradient report](../RESULTS.md#gradient-templates-and-invalid-radii) explains the
fallback policy where the references disagree. The two text cases concern missing
characters and an explicit width. Preserve the visible content and the authored sizing.

## [marker-inherit](../../../Samples.bundle/marker-inherit.svg)

Both endpoint markers should remain visible. The clip affects the middle marker.

WebKit difference 72.47% → 0.00%. resvg difference 72.31% → 0.00%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![marker-inherit base](base/marker-inherit.png)](base/marker-inherit.png) | [![marker-inherit head](head/marker-inherit.png)](head/marker-inherit.png) | [![marker-inherit webkit](webkit/marker-inherit.png)](webkit/marker-inherit.png) | [![marker-inherit resvg](resvg/marker-inherit.png)](resvg/marker-inherit.png) |

## [dash-rounded](../../../Samples.bundle/dash-rounded.svg)

Look for identical starts on the two rounded contours. The dashes start on the top tangent.

WebKit difference 66.18% → 0.00%. resvg difference 66.26% → 0.00%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![dash-rounded base](base/dash-rounded.png)](base/dash-rounded.png) | [![dash-rounded head](head/dash-rounded.png)](head/dash-rounded.png) | [![dash-rounded webkit](webkit/dash-rounded.png)](webkit/dash-rounded.png) | [![dash-rounded resvg](resvg/dash-rounded.png)](resvg/dash-rounded.png) |

## [clip-union](../../../Samples.bundle/clip-union.svg)

The two even-odd paths form a union. The overlap must stay visible and the empty clip must hide all the red.

WebKit difference 56.36% → 0.00%. resvg difference 56.36% → 0.00%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![clip-union base](base/clip-union.png)](base/clip-union.png) | [![clip-union head](head/clip-union.png)](head/clip-union.png) | [![clip-union webkit](webkit/clip-union.png)](webkit/clip-union.png) | [![clip-union resvg](resvg/clip-union.png)](resvg/clip-union.png) |

## [filter-feTile-fractional](../../../Samples.bundle/filter-feTile-fractional.svg)

The fractional tile in the upper swatch should cover the area without seams. Compare with the solid swatch below.

WebKit difference 67.71% → 0.00%. resvg difference 67.71% → 0.00%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![filter-feTile-fractional base](base/filter-feTile-fractional.png)](base/filter-feTile-fractional.png) | [![filter-feTile-fractional head](head/filter-feTile-fractional.png)](head/filter-feTile-fractional.png) | [![filter-feTile-fractional webkit](webkit/filter-feTile-fractional.png)](webkit/filter-feTile-fractional.png) | [![filter-feTile-fractional resvg](resvg/filter-feTile-fractional.png)](resvg/filter-feTile-fractional.png) |

## [compositing-groups](../../../Samples.bundle/compositing-groups.svg)

Check the intersections and the paint inside and outside each isolated group.

WebKit difference 28.81% → 0.00%. resvg difference 28.81% → 0.00%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![compositing-groups base](base/compositing-groups.png)](base/compositing-groups.png) | [![compositing-groups head](head/compositing-groups.png)](head/compositing-groups.png) | [![compositing-groups webkit](webkit/compositing-groups.png)](webkit/compositing-groups.png) | [![compositing-groups resvg](resvg/compositing-groups.png)](resvg/compositing-groups.png) |

## [gradient-radius-recovery](../../../Samples.bundle/gradient-radius-recovery.svg)

Only the first radius remains negative. The fork uses the specified fallback green there. WebKit chooses the first stop, resvg the last. The two valid gradients serve as controls.

WebKit difference 32.89% → 33.32%. resvg difference 11.27% → 31.91%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![gradient-radius-recovery base](base/gradient-radius-recovery.png)](base/gradient-radius-recovery.png) | [![gradient-radius-recovery head](head/gradient-radius-recovery.png)](head/gradient-radius-recovery.png) | [![gradient-radius-recovery webkit](webkit/gradient-radius-recovery.png)](webkit/gradient-radius-recovery.png) | [![gradient-radius-recovery resvg](resvg/gradient-radius-recovery.png)](resvg/gradient-radius-recovery.png) |

## [text-closed-path](../../../Samples.bundle/text-closed-path.svg)

Both compass labels should be complete. The first straddles a closed path’s start. The second uses the other side of the path.

WebKit difference 10.14% → 22.75%. resvg difference 10.20% → 22.82%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![text-closed-path base](base/text-closed-path.png)](base/text-closed-path.png) | [![text-closed-path head](head/text-closed-path.png)](head/text-closed-path.png) | [![text-closed-path webkit](webkit/text-closed-path.png)](webkit/text-closed-path.png) | [![text-closed-path resvg](resvg/text-closed-path.png)](resvg/text-closed-path.png) |

## [textpath-length](../../../Samples.bundle/textpath-length.svg)

The parent text specifies 250 units on each line. The first alters the glyphs and spacing, the second adjusts only spacing. Both references draw the natural widths.

WebKit difference 0.00% → 56.46%. resvg difference 0.00% → 56.30%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![textpath-length base](base/textpath-length.png)](base/textpath-length.png) | [![textpath-length head](head/textpath-length.png)](head/textpath-length.png) | [![textpath-length webkit](webkit/textpath-length.png)](webkit/textpath-length.png) | [![textpath-length resvg](resvg/textpath-length.png)](resvg/textpath-length.png) |

## [foreign-object-flex](../../../Samples.bundle/foreign-object-flex.svg)

The explicit HTML alternatives have two lines. WebKit renders them. resvg takes the SVG switch fallback.

WebKit difference 10.97% → 0.00%. resvg difference 0.00% → 11.00%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![foreign-object-flex base](base/foreign-object-flex.png)](base/foreign-object-flex.png) | [![foreign-object-flex head](head/foreign-object-flex.png)](head/foreign-object-flex.png) | [![foreign-object-flex webkit](webkit/foreign-object-flex.png)](webkit/foreign-object-flex.png) | [![foreign-object-flex resvg](resvg/foreign-object-flex.png)](resvg/foreign-object-flex.png) |

## [text-bidi](../../../Samples.bundle/text-bidi.svg)

Follow the digits, units and Hebrew words. Right-to-left runs should stay on the page.

WebKit difference 44.18% → 7.19%. resvg difference 40.57% → 44.23%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![text-bidi base](base/text-bidi.png)](base/text-bidi.png) | [![text-bidi head](head/text-bidi.png)](head/text-bidi.png) | [![text-bidi webkit](webkit/text-bidi.png)](webkit/text-bidi.png) | [![text-bidi resvg](resvg/text-bidi.png)](resvg/text-bidi.png) |

## [text-bidi-styles](../../../Samples.bundle/text-bidi-styles.svg)

The numeric token must stay beside its label and units across changes of style. Compare the right edge of the lower rows.

WebKit difference 48.60% → 5.72%. resvg difference 40.20% → 44.62%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![text-bidi-styles base](base/text-bidi-styles.png)](base/text-bidi-styles.png) | [![text-bidi-styles head](head/text-bidi-styles.png)](head/text-bidi-styles.png) | [![text-bidi-styles webkit](webkit/text-bidi-styles.png)](webkit/text-bidi-styles.png) | [![text-bidi-styles resvg](resvg/text-bidi-styles.png)](resvg/text-bidi-styles.png) |

## [text-writing-direction](../../../Samples.bundle/text-writing-direction.svg)

The marks define the anchor. Compare the location of the text on each side of it.

WebKit difference 4.08% → 0.36%. resvg difference 4.09% → 5.56%.

| Upstream | Fork | WebKit | resvg |
| --- | --- | --- | --- |
| [![text-writing-direction base](base/text-writing-direction.png)](base/text-writing-direction.png) | [![text-writing-direction head](head/text-writing-direction.png)](head/text-writing-direction.png) | [![text-writing-direction webkit](webkit/text-writing-direction.png)](webkit/text-writing-direction.png) | [![text-writing-direction resvg](resvg/text-writing-direction.png)](resvg/text-writing-direction.png) |
