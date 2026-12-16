# Native diagram labels

SwiftDraw renders a static XHTML subset inside SVG `foreignObject` on platforms with Core Text and ImageIO. It targets diagram exports such as Mermaid and diagrams.net. A label has an SVG viewport and contains ordinary XHTML elements in the `http://www.w3.org/1999/xhtml` namespace.

```xml
<svg xmlns="http://www.w3.org/2000/svg" width="180" height="64">
  <switch>
    <foreignObject x="4" y="4" width="172" height="56" overflow="hidden">
      <div xmlns="http://www.w3.org/1999/xhtml"
           style="display:flex;align-items:center;justify-content:center;height:100%">
        <div style="font:14px/1.25 Helvetica;text-align:center">
          <b>Preview ready</b><br/>42 pages
        </div>
      </div>
    </foreignObject>
    <text x="12" y="36">Preview ready, 42 pages</text>
  </switch>
</svg>
```

## What the label renderer supports

| Area | Native behavior |
| --- | --- |
| SVG placement | `x`, `y`, `width`, `height`, percentage viewports, inherited fonts and color, SVG transforms, opacity, clipping and masks |
| Block elements | `div`, `p`, `pre`, `center`, `body`, `section`, `article` and `main` |
| Inline elements | `span`, `br`, `b`, `strong`, `i`, `em`, `u`, `s`, `sub`, `sup`, `small`, `big`, `mark`, `font`, inline code and related text elements. Links preserve their text without navigation |
| CSS | SVG stylesheet selectors, source order, specificity, inline style and `!important`. [Custom properties](NativeRendering.md#choosing-styles-for-screen-and-print) share computed SVG scope and can use nested fallbacks |
| Typography | Font families, relative and absolute size, numeric weight, style, `font` shorthand, letter spacing, line height, color, background color, underline, strike-through and nested emphasis |
| Writing systems | Core Text shaping, [language-sensitive glyphs](SVGText.md#language-and-font-fallback) with `lang` or `xml:lang`, bidirectional paragraphs with `dir` or `direction`, inline `bdi` isolates and `bdo` overrides, installed font fallback, CJK, combining characters and color emoji |
| Wrapping | Normal collapsed space, explicit breaks, `nowrap`, `pre`, `pre-wrap`, `pre-line`, and emergency wrapping on request |
| Geometry | Fixed and relative block dimensions, min/max sizes, collapsed paragraph margins, inline and block padding, border-box sizing, mixed inline-block badges, single-cell table sizing, horizontal alignment, top/middle/bottom block alignment and overflow clips |
| Flex | Rows and columns in either direction with start, center and end alignment on both axes. Negative free space is allowed for the one-pixel containers used by diagrams.net |

The embedding viewport clips by default to keep neighboring diagram nodes clear. Explicit `overflow="visible"` allows the label to extend beyond its viewport. Inline direction changes follow the [Unicode mappings in CSS Writing Modes](https://www.w3.org/TR/css-writing-modes-3/#unicode-bidi).

### Direct children of a flex container

Each direct child that participates in layout gets its own box after the
display rules have been resolved. Two spans in a column can have separate
widths and baselines. Emphasis inside either span stays in that line.
An inline flex container used as a child still lays out its own children
with flex. Whitespace between items creates no extra rows, even under
`white-space: pre`. Nonbreaking spaces remain part of the content. See
[CSS Flexbox §4](https://www.w3.org/TR/css-flexbox-1/#flex-items) and
[CSS Display §2.7](https://www.w3.org/TR/css-display-3/#transformations).

The [Gateway sample](../Samples.bundle/foreign-object-flex-items.svg)
places a flex column on the left and fixed boxes on the right. Compare
the two halves at a horizontal offset of 112 units. In `flex-column`
the 88 × 24 name box starts at (12, 14) and the 64 × 24 port box starts
at (24, 38). The `gateway-control` and `port-control` boxes must show
the same words at (124, 14) and (136, 38), including the italic 80.

### Right-to-left flex labels

In a row with `dir="rtl"` or inherited `direction:rtl`, the first item
starts on the right. In a column, `align-items:flex-start` places the
right edges together. Each item retains its own text direction. Use an
explicit direction for the container when item order matters. Core Text
can infer a paragraph direction from `dir="auto"`, but the flex container
uses left-to-right placement in that case.

`row-reverse` and `column-reverse` swap the flex start and end edges
and keep source paint order. In an RTL reversed row, `justify-content:flex-start`
places the group on the left and `justify-content:start` places it on the
right. Physical `left` and `right` values for `justify-content` select those
edges in a row and both act as `start` in a column. See
[CSS Flexbox §5.1](https://www.w3.org/TR/css-flexbox-1/#flex-direction-property)
and [CSS Box Alignment §4.1](https://www.w3.org/TR/css-align-3/#positional-values).

The [RTL sample](../Samples.bundle/foreign-object-flex-rtl.svg) pairs
each flex label with a fixed control 144 units to its right. In the row
at y = 5, A starts at x = 96 and B at x = 72. In the column below, A
starts at (96, 30) and B at (116, 50). Their right edges meet x = 140.

### Glyphs and baselines

The renderer keeps glyphs as positioned vector outlines through the existing display list. For color fonts without usable monochrome outlines, it draws each distinct glyph of a run into a small native image at up to four samples per CSS pixel. Each image is bounded to approximately one megapixel. Glyph images preserve their original baseline, scale and transparency.

The local Helvetica, Courier and Times families use browser-compatible ascent metrics. Core Text reports smaller ascents for these fonts. Label layout adds 15% of the unadjusted ascent plus descent, rounded in CSS pixels, to the local ascent. It rounds the baseline after flex placement and before SVG transforms. The adjustment follows the behavior documented in [WebKit's Core Text font metrics](https://github.com/WebKit/WebKit/blob/main/Source/WebCore/platform/graphics/coretext/FontCoreText.cpp). SVG text outside XHTML retains its own positioning rules.

## Fallback and limits

The parser stores mixed text and inline elements in source order. XHTML IDs, styles and nested graphics stay outside SVG definition and resource lookups. No script runs, no HTML importer is invoked, and the label renderer issues no file or network requests. External images, frames, video, canvas, nested SVG, MathML, CSS background images, transforms and grid layout are outside the supported subset.

A `switch` uses the first supported direct child whose conditions match. The XHTML extension URI is recognized for `foreignObject`. Unsupported material can select a later SVG fallback and produces a warning. An intentionally hidden or zero-size supported branch consumes the selection. If there is no applicable fallback, SwiftDraw reports missing content and omits the unsupported label as a whole. On platforms without Core Text and ImageIO, the same fallback rules apply.

The renderer checks the effective CSS declarations after the cascade. Overridden styles and XHTML subtrees hidden with `display:none` do not trigger a fallback. Text shadows are omitted with a warning. If Core Text declines a complex paragraph, the entire label follows the normal fallback path.

This is a diagram label layout engine. It does not implement general web-page layout. Examples of differences include multi-cell table sizing, floats, positioned HTML, grid, full flex sizing, general margin collapse across empty blocks, CSS animations and arbitrary CSS expressions. Unknown decorative CSS properties may be ignored. Fonts and glyph availability depend on the host. A static SVG text branch gives exporters a portable fallback.

Layout and painting keep a cursor for each pending box and inline span.
An attachment finishes before its parent shapes the rest of the paragraph.
This preserves glyph order, direction, surrounding spaces and the style of
each returning sibling. If the paragraph needs a fallback, later siblings
do not spend the layer budget. The selected branch and its enclosing
`use` instances also keep their positions off the call stack. The worker
tests combine 16 references and 16 selected branches with a 32-level
XHTML label on a 512 KiB thread.

Per-label ceilings protect both checked and unchecked calls. Matched style
processing counts the authored declarations and changed values after
substitution. The shared CSS work budget also bounds expansion before the
label is laid out. Checked operations charge the enclosing work, layer
and image budgets.

| Resource | Local ceiling |
| --- | ---: |
| XHTML elements | 1,024 |
| XHTML nesting | 32 levels including the direct child |
| UTF-8 text and attribute bytes | 65,536 |
| Matched style processing | 262,144 bytes |
| Font variants | 256 |
| Font families per value | 64 |
| Font size | 4,096 CSS px |
| Lines | 4,096 |
| Placed glyphs | 65,536 |

## Reproducing the checks

Run from the package root on macOS. The developer-only reference tools require a GUI session. The native package has no browser dependency.

```sh
swift test -j 1 --filter 'ForeignObjectTests|ColorGlyphTests|ConditionalProcessing'
swift build -j 1 -c release --product swiftdrawcli
swift build -j 1 -c release --package-path Tools/swiftdraw-diff
diff_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-diff
"$diff_tool" report --swiftdraw-path "$PWD/.build/release/swiftdrawcli" \
  --resvg --scale 2 --out .build/label-samples Samples.bundle/foreign-object-*.svg
```

The core samples cover span-wrapped paragraphs, the one-pixel flex pattern, multilingual wrapping, inline direction changes, padding, script positioning, color emoji and clipping. The separate [corpus](../Tools/Corpus/README.md) contains actual exports and region checks for node labels, edge captions and arrowheads. Region checks matter because a missing word can occupy a tiny fraction of the image.

To measure typography, generate seven offline SVG sheets, render at 3×, and score each cell.

```sh
swift Tools/LabelMetrics/measure.swift generate .build/label-metrics/input
"$diff_tool" report --swiftdraw-path "$PWD/.build/release/swiftdrawcli" \
  --scale 3 --out .build/label-metrics/results .build/label-metrics/input
swift Tools/LabelMetrics/measure.swift score .build/label-metrics/results
```

Each sheet draws the same three-letter word across 13 sizes and four line heights. The scorer composites transparent PNGs over white and finds the center of mass of dark ink in each cell. For each pixel the weight is the larger of zero and 200 minus its red channel. The scorer rejects empty cells and writes x/y displacement in CSS pixels and an ink-mass ratio to `label-metrics.csv`. The y displacement estimates baseline alignment. It does not verify glyph identity.

## Reference observations

On macOS 27.2.1 with WebKit 22625.2.8.11.9, font smoothing disabled and resvg 0.51.0, all 52 region checks across six diagram exports passed at 1×, 2× and 3×. These included all 21 Mermaid labels missing in SwiftDraw 0.31.0, plus the two multi-line diagrams.net nodes. The following figures are the percentage differences reported by `swiftdraw-diff` against WebKit. A rounded 0.00% indicates no differences above the tool's threshold.

| Export | 1× | 2× | 3× |
| --- | ---: | ---: | ---: |
| Mermaid 10.9.5 | 0.00% | 0.00% | 0.00% |
| Mermaid 11.17.2 | 0.00% | 0.00% | 0.00% |
| Mermaid 12.4.1 | 0.00% | 7.34% | 7.76% |
| diagrams.net 32.8.3 | 0.10% | 0.00% | 0.76% |

The visible residuals for Mermaid 12 concentrated along the outlines of filtered nodes. Removing just the drop-shadow filter in a temporary comparison left all labels intact and reduced the 2× difference to 0.00%. Removing only the labels left 9.06% difference against WebKit and 0.00% against resvg. This isolates the discrepancy to filtered-edge rasterization. resvg does not provide an XHTML reference for these labels.

The original seven focused label samples were below 0.36% difference against WebKit at each scale and reported 0.00% at 2×. In the 364-case typography sweep, the mean absolute y displacement fell from 0.9408 to 0.0077 CSS px after the font and baseline correction. The largest measured residual was 0.0260 CSS px. These are observations on one system. Installed fonts, font revisions and rendering engines can change the numbers.
