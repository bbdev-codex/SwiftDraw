# Loading and drawing third-party SVGs

On Apple platforms, use the throwing APIs when rendering files supplied by readers or remote services.
They expose a resource limit as `SVG.LimitError`, malformed input as `SVG.ParseError` and task cancellation
as `CancellationError`. A recoverable SVG feature error may still result in a successful document.
Use the initializer's `diagnostics` callback to collect those issues.

```swift
import CoreGraphics
import Foundation
import SwiftDraw

func drawIcon(_ data: Data, into context: CGContext) throws {
    var limits = SVG.Limits.untrusted
    limits.maxInputBytes = 2 * 1024 * 1024
    limits.maxOutputPixels = 512 * 512
    let target = CGRect(x: 0, y: 0, width: 128, height: 128)
    let svg = try SVG(parsing: data, defaultViewport: target.size, limits: limits)
    try context.draw(svg, in: target, limits: limits)
}
```

The caller controls the initial data buffer and destination. Read at most the permitted bytes from the
source, check the destination dimensions before creating its bitmap, and limit concurrent operations.
For example, a 128-point square at 3× occupies 147,456 device pixels. A checked draw measures the
intersection with the caller's clip after applying the context's transform. It restores graphics state
and the caller's path even on failure. Discard a partially painted bitmap if the operation throws.

If you transform the context yourself, save `let baseCTM = context.ctm` first. For example, a raw
bitmap context often needs a translation and vertical flip to put the origin at the top left.
After applying those transforms, call `try context.draw(svg, in: target, baseCTM: baseCTM, limits: limits)`.
Core Graphics places pattern tiles relative to that original coordinate system. The pixel budget
still uses the transformed destination and clip. The simpler overload above assumes the context
is already in its default coordinate system.

For vector output use `try svg.pdfData(size: pageSize, limits: limits, maxBytes: byteLimit)`.
This checks page dimensions, rendering resources and the bytes accumulated in the PDF data consumer.
The budget stays active while the page closes, including pattern callbacks that Core Graphics defers
until after a normal draw returns. A draw into a caller-owned PDF context can only report failures
that occur before the call returns.
An oversized stream throws `SVG.PDFError.byteLimitExceeded`. No partial data is returned.

PDF gradients retain vector colour shading and the outline of the painted shape. If every stop has
the same alpha, the renderer combines it with the fill or stroke opacity. For varying stop alpha,
Core Graphics needs a separate soft mask. The renderer samples the visible mask at up to twice the
PDF page resolution, within a 16 Mi pixel ceiling. The mask counts towards `maxSurfacePixels` until
the gradient has been drawn. Sampling costs one setup unit plus one unit per 16 mask pixels
against `maxWork`. Direct bitmap drawing uses the native gradient without this extra surface.
The cache estimate counts the native stops and any retained source stops for varying alpha.

SVG masks also charge sampling work before allocation. A single clip enclosing all mask content
can narrow the surface to its overlap with the destination. Bitmap drawing allows a pixel around
the edge for antialiasing. PDF masks usually get extra space for Quartz interpolation. An
object-relative mask that starts with a rectangle aligned to device pixels can use that exact
rectangle if it lies inside the mask region and contains all subsequent fills. This keeps the
outer edge from fading at thumbnail scales. Strokes, gradients, nested states and fractional or
rotated edges retain the extra margin. A mask wholly outside the destination hides the target
without allocating a surface. When the mask has no common enclosing clip, the renderer uses
the destination clip.

## Remote SwiftUI images

`AsyncSVGView` parses downloaded data off the main actor with `SVG.Limits.untrusted`. It uses the
configured URL session, including the session supplied by `asyncSVGURLSession(_:)`. A limit
exceeded during transfer or parsing reaches the view's failure phase as an `SVG.LimitError`.
Changing the request or removing the view cancels outstanding work.

The resulting `SVGView` uses ordinary, nonthrowing drawing. The loading budget ends
when parsing finishes. To enforce a budget on each draw and handle drawing errors,
use [checked drawing](NativeRendering.md#drawing-an-image) or
`svg.pdfData(size:limits:maxBytes:)` with explicit limits.

On iOS 15, macOS 12, tvOS 15, watchOS 8, visionOS and later, SwiftDraw rejects a declared
response size above the input limit and counts the bytes actually delivered. It stops collecting
the response if a missing or inaccurate header hides an oversized body. URLSession can buffer
additional bytes internally. On earlier systems, URLSession buffers the entire response before
SwiftDraw can enforce the input limit. If a hard transfer cap is essential on those systems,
use a bounded transport and pass the resulting data to the throwing initializer.

Streaming adds CPU work because URLSession delivers individual bytes. SwiftDraw appends them to
the parser input in 16 KiB blocks. On an arm64 Mac running macOS 27.2.1, streaming added about
14 ms per MiB for large test bodies. The table shows median elapsed time for three paired loads.
Both loaders used optimized transfer code and the same debug build of the checked parser.
An in-memory `URLProtocol` served a 20 × 10 SVG padded with an XML comment of the stated size.
The measurements include parsing and exclude network latency.

| Comment size | Buffered | Streamed |
| --- | ---: | ---: |
| 4 KiB | 0.63 ms | 0.74 ms |
| 64 KiB | 1.59 ms | 2.53 ms |
| 1 MiB | 18.55 ms | 31.69 ms |
| 4 MiB | 71.66 ms | 127.37 ms |

## Presets

`SVG.Limits()` starts with `.default`. `.untrusted` applies tighter ceilings for third-party content.
Both are value types. Change a copy to fit the caller's display and memory budget.
Negative resource ceilings act as zero. The minimum filter downsampling factor is one.
The table uses binary units, so 1 MiB is 1,048,576 bytes and 1 Mi pixel is 1,048,576 pixels.

| Property | Default | Untrusted | What counts |
| --- | ---: | ---: | --- |
| `maxInputBytes` | 64 MiB | 32 MiB | XML source data, including both compressed and expanded sizes for SVGZ |
| `maxXMLBytes` | 64 MiB | 32 MiB | UTF-8 bytes of element and attribute names, values, character data and CDATA |
| `maxElements` | 100,000 | 24,000 | XML elements, including foreign namespaces |
| `maxDepth` | 512 | 96 | XML nesting, counting the root as one |
| `maxRecursiveDepth` | 16 | 16 | Recursive structures such as nested SVG viewports and text spans |
| `maxSelectorDepth` | 32 | 32 | Compound selectors in a CSS chain |
| `maxDimension` | 16,777,216 | 1,048,576 | Longest viewport or PDF page side, in user units |
| `maxPathSegments` | 1,000,000 | 250,000 | Parsed segments, extra curve subdivisions for text and stroking, and estimated dash components |
| `maxReferences` | 20,000 | 8,000 | Reference expansions |
| `maxReferenceDepth` | 16 | 16 | Reference nesting |
| `maxLayers` | 200,000 | 40,000 | Layer tree construction |
| `maxCommands` | 1,000,000 | 250,000 | Generated or executed drawing commands |
| `maxEmbeddedBytes` | 48 MiB | 16 MiB | Decoded payloads of embedded resources |
| `maxImagePixels` | 32 Mi pixels | 12 Mi pixels | First-frame raster pixels and rendered color glyphs |
| `maxDecodedImageBytes` | 128 MiB | 48 MiB | Decoded raster storage including channel depth and row alignment |
| `maxFontBytes` | 32 MiB | 8 MiB | Uncompressed font data |
| `maxOutputPixels` | 128 Mi pixels | 24 Mi pixels | Clipped device-space output area |
| `maxSurfacePixels` | 64 Mi pixels | 16 Mi pixels | Concurrent offscreen surfaces and scratch storage in RGBA8 pixel equivalents |
| `maxFilterWork` | 512 Mi | 64 Mi | Pixel operations weighted by filter type and parameters |
| `maxFilterDownsamplingFactor` | 1 | 1 | Maximum reduction in [filter resolution](#filter-resolution) along each axis to fit the budget |
| `maxWork` | 32,000,000 | 8,000,000 | Implementation-dependent parsing, expansion and drawing work units |

Depth, recursive depth, CSS selector depth, reference count and reference depth cannot be increased
above their default ceilings. These protect the stack and limit recursive expansion. A limit error
identifies the `resource` and effective `limit` without including document text.

The layer builder walks groups, `use` targets and selected `switch` branches
with explicit stacks. A pending instance keeps its cycle guard through its
last local filter image. Clip intersections and object bounds use their own
stacks. Measuring a box still stops at 32 levels. Boxes for `transform-box:
fill-box` that depend on each other stop at `maxRecursiveDepth`. If any child is unknown,
a clip or mask cannot rely on the partial box. A context paint may use the
known siblings and report a warning. Checking conditional attributes spends
work on each visit, including rejected choices in a reused `switch`.

The parser keeps a cursor for each level when collecting definitions.
Entering an embedded viewport changes the coordinate system for its
descendants. Leaving it restores the parent’s dimensions and inherited
style for the next sibling, even if parsing throws. When the document
is released, the parser drains uniquely owned groups and XML children
iteratively. A caller that still owns a subtree keeps its descendants.

A text run can use a pattern whose tiles contain more text. The builder
reserves each pattern reference in paint order and expands its tile
after shaping that text element. This keeps the text layout frames off
the stack during tile expansion. The same depth and work limits apply.
The [worker tests](../SwiftDraw/Tests/LayerTree/LayerTree.WalkTests.swift)
request a 512 KiB stack. [Embedded image tests](../SwiftDraw/Tests/EmbeddedSVGTests.swift)
check the deepest mark through both a bitmap and a PDF page. The requested stack size
describes the test environment. Clients can use ordinary worker queues.

Each top-level checked parse or draw gets a new budget. Nested operations also charge enclosing
budgets. A failed operation preserves the first exceeded limit even if a tolerant parser or callback
otherwise ignores it. Sibling effects reuse released surface capacity. Filter work accumulates for
the entire draw, so repeatedly evaluating a small filter can exhaust the work limit.

A short SVG can still exceed `maxPathSegments`. For example, a large `pathLength`
or a very short `stroke-dasharray` can create many thousands of dashes on one
line. SwiftDraw accounts for each component of the repeated pattern before
drawing, using the control polygon length as an upper bound for curves and
allowing the pattern to restart on each subpath. Length bounds use double
precision so small segments remain measurable before a large scale transform.
Rectangles and ellipses use the perimeter of their bounding rectangle as the
work bound, independent of its origin. For `pathLength` calibration, rounded
corners contribute an ellipse measured with
[Ramanujan's second approximation](https://mathworld.wolfram.com/EllipsePerimeter.html).
An unrepresentable component count exceeds any integer limit.

Inline styles and dash lists also spend parsing work. The initial attribute
pass reads one CSS declaration at a time, keeping semicolons inside strings
and functions intact. Dash lengths are charged as they are read, even when
a later invalid token would discard the list. Each element that computes a
list from a rule or reference pays for the length conversions. Descendants
can inherit the resolved values without converting them again.
The [dash example](../Samples.bundle/dash-declarations.svg) shows the same
pattern set by a rule, a reused path and an enclosing group.

[Custom properties](NativeRendering.md#choosing-styles-for-screen-and-print)
also spend parsing work. Scopes compute inherited values on demand. A flat
list represents the nested fallbacks for each value. An iterative graph
walk finds cycles, including references in unselected branches. The parser
charges for definitions, inherited storage, tokens and every emitted byte.
A short declaration that repeatedly doubles a variable can therefore
exceed `maxWork`. Use the throwing loader to distinguish this condition
from an ordinary missing property that can use a fallback.

On Apple platforms `lh` and `rlh` can require an installed or embedded
font to resolve an SVG length. Explicit line heights and zero multiples
avoid that lookup. An implicit line height uses the first available
face at the requested size. A per-document cache holds at most 256
measurements, keyed by size, family list, weight, style and the requested
metric. New entries replace the oldest ones. Sizes over 4,096 points,
more than 64 families or over 8,192 bytes of family names retain the
portable estimate.

The same cache holds advances for `ch` and `ic`, including a miss
when no face supplies the requested glyph. Root units `rch` and `ric`
use the root's font, writing mode and orientation. Each lookup skips ranges
that exclude the character before opening the source. It also checks
that the loaded font maps the requested character to a nonzero glyph.
The search stops at the first usable glyph. The vertical and horizontal
measurements have separate keys. An interrupted lookup cannot create
a cached miss.

[The advance drawing](../Samples.bundle/font-advance.svg) compares
zero and 水 with numeric controls. Vertical mixed text leaves 水 upright
and turns zero sideways. Without a usable measurement, each upright
vertical glyph and each 水 occupies one em. A horizontal or sideways
zero occupies half an em.

The [height drawing](../Samples.bundle/font-heights.svg) uses the first
available face for `ex`, `rex`, `cap` and `rcap` under the same bounds.
For x-height, SwiftDraw looks for the top of a lowercase x above the
baseline, then checks the reported x-height. The fallback is half an em.
An unspecified family retains the original half-em behavior. An explicit
family, even `serif`, enables measurement. For cap height, a face missing
the metric supplies its ascent. Sizes outside the lookup bounds use an
em. A parser without a font engine continues to reject cap-height units.
Zero factors and zero sizes avoid the font lookup even in a filter or
a dash pattern.

The document also reuses the result of each font declaration's source
search across layout and rendering. The first lookup charges for the
source and format hint before hashing a data URL. Repeated lookups
identify the declaration by index. Decoded fonts still count against
`maxFontBytes`. A resource error interrupts the whole operation, including
a search that could otherwise continue to the next family.

CSS `unicode-range` lists spend work before collecting or sorting ranges.
The parser merges overlapping intervals and never expands wildcards into
individual code points. A declaration shares its interval table across
the document. A font whose declared range excludes the space character
cannot supply the normal line height. This check precedes decoding.

When a face has a restricted range or two faces share a PostScript name,
the renderer charges for the text, each font probe and each new attributed
span. Adjacent letters assigned to the same face use a single span. Each
selection pass remembers at most 256 single-scalar hits and misses.
[The two-subset drawing](../Tools/Corpus/Review/Lengths/README.md#two-subsets-with-the-same-postscript-name)
shows why the choice of face matters even after shaping.

When a document has range restrictions, each SVG text section or XHTML
label collects its distinct scalars once, including space for line metrics
and the single-scalar forms of composed clusters. A disjoint subset can
be skipped before opening its first source. This inventory spans paint
boundaries so the same face number identifies the same font when a run
is later turned, fitted or painted. A range match authorizes a lookup.
It does not guarantee that the font contains the glyph. Even a font
that turns out to lack a requested glyph counts against `maxFontBytes`
once decoded.

Inline XHTML spans can share a cluster across a style boundary. Their
font cache uses the original family bytes. This keeps distinct CSS
aliases apart even when the names have canonically equivalent Unicode
spellings. The [cluster matching rules](https://www.w3.org/TR/css-fonts-4/#cluster-matching)
allow a precomposed glyph to supply a base and mark. When a font lacks
a requested variant, the renderer keeps the preferred face for the base
and lets Core Text process the original sequence for system fallback.
A joiner after a single non-cursive letter gets an attribute boundary
to prevent replacement of a supported letter in a private font.
The source text and UTF-16 offsets stay unchanged.

Sharing the contents of a marker saves storage. Each placement still visits
its paths, clips and dashes, so command generation charges that geometry to
`maxWork` each time. Filter bounds count the geometry they traverse. Checks
for reference cycles also charge visits to edges already rejected.

When drawing with limits, SwiftDraw counts each use of native path elements
and each dash list. It also charges repeated painting against the device-space
overlap of the drawing bounds and the current clip. Bounds include curve control
points and the possible reach of stroke joins and caps. Only complete groups of
pixels incur additional area work.

| Drawing operation | Device pixels per work unit |
| --- | ---: |
| Opaque path fill or stroke | 512 |
| Translucent path fill or stroke | 128 |
| Vector clip or stroked outline clip | 256 |
| Image draw, gradient or opacity group | 64 |
| Transformed pattern tile | 64 |

Gradients cover the clip and charge one additional unit per stop. These work
charges accumulate even when siblings reuse surface capacity.

An opacity group pays for the bounds of what it paints, and reserves a surface of that
size. The renderer reads ahead to find them, once for a group and everything inside it.
In a bitmap the layer gets the same bounds, so a chart can have thousands of translucent
marks. A PDF page stores them with each group. A filter or a gradient inside a group can
reach as far as the clip.

Core Graphics records the contents of a pattern once and repeats them for each tile,
in a bitmap as well as whenever the PDF is drawn. Each fill therefore pays for the
contents of every tile it shows, at one unit per drawing command plus the area and
edges it covers. Tiles with patterns inside them multiply. Five levels with four fills
each fit in 1.5 KB and ask for hours of drawing, so the fill fails before it starts.

Area alone does not bound a path. Core Graphics sorts the edges that start on a row of
pixels and visits every active edge at each crossing, so a path of 64 KB that folds over
itself can keep it busy for over a minute. SwiftDraw estimates those visits from the number,
height and overlap of the edges, and charges one work unit for 128 of them. This covers
fills, strokes with their joins, caps and dashes, and clips. It stays small for ordinary
artwork. [CGRasterWork](../SwiftDraw/Sources/Renderer/CGRasterWork.swift) is fitted to the
behaviour of macOS 27.2, so check it again when the platform's rasterizer changes.

The renderer reserves six passes per pixel for a Gaussian blur. For linear-light interpolation
of mixed colours it charges another eighteen passes, one floating-point plane and two scanlines
before allocating the extra storage. It reuses that plane across colour channels. Single-colour
fills and alpha-only shadows stay on the accelerated byte path. The blur radius does not multiply
the scratch allocation or the number of passes.

Offscreen masks and filters use the largest scale that fits their pixel and side limits
after rounding both dimensions up. A very thin region still needs at least one pixel
on each axis. The checked draw charges these rounded dimensions before allocation.

### Filter resolution

Checked filter draws estimate the cost of the normal offscreen resolution before
allocating it. If a PDF's optional antialiasing sample grid is too expensive, the
renderer tries one sample per page unit. By default it goes no lower for this reason.
An application can set `limits.maxFilterDownsamplingFactor = 4` to let the renderer
sample a filter at down to one quarter resolution along each axis. This can soften
fine textures. It changes neither the page bounds nor how paths outside the filter
are drawn. Independent pixel and side caps still apply even at the default factor.

The estimate accounts for preceding work, any enclosing resource scopes, live surfaces,
shear padding and potential mixed-colour planes. The filter graph identifies blur
outputs used solely for alpha. A bounded search chooses a scale using rounded buffer
dimensions, without charging candidate sizes. The actual passes and live reservations
remain subject to every limit. For example, after one filter uses most of the total
work, a later one can still fail even at the smallest permitted resolution. Handle
`SVG.LimitError` in the same way as for any other checked draw.

### Filter primitive costs

An `feTile` result reserves the same destination space regardless of repetition count.
An integral tile uses row copies at four work units per output pixel. A fractional tile
uses eight units for interpolation. A skewed or rotated tile uses up to sixteen to check
the four neighbouring input positions against the transformed tile. Interpolation excludes
clipped neighbours to avoid transparent seams. Exact pixel phases can share row or column
copies. Spacing follows the [authored period](https://www.w3.org/TR/filter-effects-1/#feTileElement)
even where a reference renderer rounds it to a whole pixel. A clipped draw can retain the
offscreen source tile as well as the visible output, with the full intermediate rectangle
charged to the surface limit.

Diffuse and specular lighting read the input alpha in a fixed 3×3 neighbourhood, without a
separate height or normal buffer. Native pixel spacing costs sixteen work units per output
pixel. An explicit kernel distance costs forty-eight because each of the eight neighbouring
positions may require four alpha samples for bilinear interpolation. Large distances never
enlarge the kernel.

Convolution charges the kernel size times the number of potential samples at each position,
from one for integral offsets to four for offsets fractional on both axes. The work and
surface checks include the expanded kernel before allocating it. A wrapping edge can
require the whole filter region even when the destination is clipped to a small rectangle.
The implementation also bounds the product of nonzero taps and pixels at 268,435,456.

Each `feDisplacementMap` reserves eight work units per output pixel. It uses the two input
bitmaps and the result, without a separate displacement buffer. A clipped draw can read
source pixels outside the visible area. The renderer expands the clip by half the absolute
scale along each transformed axis plus one pixel for interpolation, subject to the filter
region and device limits. The work and surface budgets include that expanded area.

## Resource handling

- All file-based entry points, including Swift source and SF Symbol generators, read local regular
  files only. File size is checked against the remaining source allowance before allocating and again
  while reading. Source and symbol generators use the default parse and layer limits. Explicit
  symbol variants share the same operation. Generated text itself can exceed the size of the input.
- SF Symbol export visits ordinary groups with an explicit stack up to `maxDepth` and applies each
  group's clip when leaving it. User-space paths share one clip. Bounding-box clips follow each path.
  The work allowance covers repeated geometry, comparisons between contours and possible edge
  pairs in overlapping clip or stroke operations. Transformed fills, clip intersections and expanded
  strokes count towards `maxPathSegments`. Nested even-odd contours also respect `maxRecursiveDepth`, including
  when an outer contour appears after the holes it encloses.
- On platforms with a system zlib module, the XML parser reads one gzip member for SVGZ
  files and embedded images. It verifies the checksum and length and rejects truncated,
  concatenated and trailing data. Each 16 KiB chunk shares the enclosing document's byte
  allowance. The expanded bytes go through the same prolog and XML checks as ordinary SVG.
- Older exports declare [entities in an internal DTD subset](../Samples.bundle/entities.svg).
  SwiftDraw replaces references to them before handing data to Foundation, so that no expansion
  escapes the limits. The expanded document counts towards `maxXMLBytes`, entities can refer to
  each other up to 16 levels deep, and a cycle makes the document invalid. `PUBLIC` and `SYSTEM`
  declarations are accepted. External entities and external subsets are never read.
- Embedded resources are read from data URLs. SVG image and font references do not authorize
  file reads or network requests. Loading the outer document is a separate caller responsibility.
  Only a fragment such as `#mark` resolves a local definition. A reference such as `icons.svg#mark`
  cannot select an unrelated element in the current document.
- Base64 payload length is checked before decoding. For raster data, both file signatures and ImageIO
  types must agree with the supported type. SwiftDraw recognizes PNG, JPEG, GIF, WebP and AVIF when
  available on the platform. An omitted MIME type can be inferred from a recognized raster signature.
  The first frame is used. Its dimensions, bit depth and row storage are checked before requesting pixels.
  ImageIO can supply a valid header and a complete status for a PNG with no readable pixel stream.
  SwiftDraw asks the frame's provider for the decoded rows before admitting it to the command list.
  A failed read produces a missing-content diagnostic. An image that the decoder can partially
  recover may still be displayed. This check does not verify every container checksum.
  The image retains its color profile and original encoding for PDF export where available.
  The temporary read can add up to one decoded frame to the working set, in addition to decoder scratch space.
- Data URL scans and raster metadata checks each cost one setup unit and one work unit per 16 input
  bytes, including malformed data. Uses of one image definition share its decoded payload. Embedded
  SVG content still expands at each placement and shares the outer document's XML and reference
  limits. Repeated placements of an invalid bitmap share the failed probe.
- Embedded fonts are cached per document. WOFF and WOFF2 decoding checks the expanded table stream
  and reconstructed font before growing buffers. A separate 64 MiB per-font ceiling applies to compressed
  fonts even when `maxFontBytes` is higher. The [WOFF2 header](https://www.w3.org/TR/WOFF2/#woff20Header)
  gives a size estimate, so the decoder also accounts for actual reconstruction.
- Font-family and source lists spend work as each entry is parsed. The builder indexes
  embedded families once per document. Reusing a long list in multiple runs, matching
  many faces in one family, testing sources and rebuilding a native font cascade all
  spend additional work. The line setup charge includes a single ordinary name up to
  64 UTF-8 bytes. Longer names spend work for the additional bytes. Creating a native
  graphics font from cached bytes also has a size-dependent work charge. The byte
  limit on decoded fonts applies separately.
- Work charges include extra gradient stops for linear-light interpolation and the path elements
  in glyph outlines. A cached glyph count is reused within a font run, and each copy of the outline
  is charged before being added to the final drawing.
- Filter charges include source graphics, active intermediate results and temporary storage. Turbulence
  uses the octave count and convolution uses the kernel size. Mask and opacity surfaces stay charged
  through compositing. Pattern checks cover tile size and repetition count. When parsing text,
  the color glyph renderer charges each distinct rasterized glyph against the surface budget.

## Operational limits

Cancellation is cooperative. Parsing, expansion, drawing and long pixel loops poll the current Swift
task. Individual Foundation, ImageIO, Core Text, Core Graphics and Accelerate calls can finish before
cancellation is observed. Budgets apply to a single operation. They do not cap process memory, platform
decoder scratch buffers, caller caches, or the combined cost of concurrent jobs. Isolate each destination
context to one drawing operation at a time and apply an independent cache policy.

SwiftUI views share filter results only for drawings with filter layers. The shared cache
uses an advisory 128 MiB cost limit that includes retained drawing commands. Each drawing
has a hard bitmap allowance of 128 MiB minus that command estimate. When full, it can
replace an older slice of the same layer or skip caching a new result. A deferred background
fill must fit the same rounded bitmap limits as exports, including any clip offset. A draw
that cannot defer its filters evaluates them directly.

Legacy bitmap exports check the final backing scale, a 32,768-pixel side limit and an area limit of
64 Mi pixels on macOS, 24 Mi pixels on UIKit platforms, and 4 Mi pixels on watchOS. Oversized PNG
and JPEG exports throw. Nonthrowing rasterization returns an empty image. Use checked drawing for
per-document policy, cancellation reporting and explicit control over the allocation.

Run the boundary and API regression tests with
`swift test -j 2 --filter 'SVG.*LimitsTests|SVGResourceBudgetTests|SVGCheckedDrawingTests'`.
