# Using the maintained SwiftDraw fork

The Swift package exports the `SwiftDraw` library and the `swiftdrawcli`
executable. An application needs only the library product. The root package
has no remote package dependencies. The visual comparison executables are
in separate developer packages. Only reference tooling uses WebKit.

The fork supports macOS, iOS (including iPhone Duo) and iPadOS.
These platforms define the [release checks](#maintaining-the-fork).
Other deployment targets inherited in the package manifest carry no
additional support commitment.

## Installing the fork

This fork of [Simon Whitty’s SwiftDraw](https://github.com/swhitty/SwiftDraw)
retains the original history, attribution and [zlib license](../LICENSE.txt).
The license covers commercial reuse. Keep the notice in source distributions
and clearly mark altered sources.

Use Swift 6.2 or later. In `Package.swift`, add the following entry to the
package's `dependencies` array. This example pins the revision checked in the
[Apple rendering study](../Tools/Corpus/RESULTS.md#revision-fde96e2).
The `0.31.0` tag still points to the unmodified upstream release.

```swift
.package(
    url: "https://github.com/bbdev-codex/SwiftDraw.git",
    revision: "fde96e299ac31d9fb15414b4755aed52b3dfafd1"
)
```

Add the library to the consuming target's `dependencies` array.

```swift
.product(name: "SwiftDraw", package: "SwiftDraw")
```

## Loading in an application

For a trusted bundle asset, use `SVG(named: "logo.svg")` or
`SVG(fileURL: file, options: .default)`. For user files use the throwing
initializers and set resource limits. Keep file access and document
selection in the application. The file initializers read regular local
files. Parsing and drawing an SVG do not trigger network requests.
For an HTTPS image, apply your request, redirect, file size and cancellation
policies before passing the downloaded bytes to the parser. SwiftUI clients
can also use [AsyncSVGView](ResourceLimits.md#remote-swiftui-images),
which downloads the requested document with a URL session.

```swift
import CoreGraphics
import Foundation
import SwiftDraw

enum ArtworkError: Error {
    case missingContent
}

func renderPage(from url: URL) throws -> Data {
    let counts = SVG.DiagnosticCounts()
    var policy = SVG.Limits.untrusted
    policy.maxInputBytes = 8 * 1024 * 1024
    let size = CGSize(width: 640, height: 360)
    let svg = try SVG(
        parsingFileAt: url,
        options: .default,
        defaultViewport: size,
        limits: policy,
        diagnostics: { counts.record($0) }
    )
    guard counts[.missingContent] == 0 else { throw ArtworkError.missingContent }
    if counts[.invalidElement] > 0 || counts[.unsupportedElement] > 0 {
        guard svg.hasDrawingCommands else { throw ArtworkError.missingContent }
    }
    let scale = min(size.width / svg.size.width, size.height / svg.size.height)
    let page = CGSize(width: svg.size.width * scale, height: svg.size.height * scale)
    return try svg.pdfData(size: page, limits: policy, maxBytes: 8 * 1024 * 1024)
}
```

The data and string equivalents are `SVG(parsing: data, limits: .untrusted)`
and `SVG(parsingXML: text, limits: .untrusted)`. Use the data API for SVGZ.
An inaccessible file can throw a Cocoa error. Cancellation throws
`CancellationError`. An exceeded resource limit reports
`SVG.LimitError.resource` and its `limit`.

A nonthrowing file or bundle load checks the file's bytes, options and
viewport on each automatic cache hit. URLs with new contents cannot reuse
an obsolete snapshot. Changing an option can replace the entry. The throwing
APIs always apply the caller’s policy and diagnostics independently.
See [cache costs](RetainedCost.md) for accounting and manual eviction.

### Choosing styles for screen and print

By default, SwiftDraw selects screen styles. For a separate print version,
load the same input with
`try SVG(parsing: data, options: [.printMedia], limits: .untrusted)`.
Embedded SVGs use the same medium. Exporting either drawing to PDF keeps
its chosen appearance. Keep the options in any cache key you manage.

The light colour scheme is the default on either medium. For a dark page,
add `.darkColorScheme` to the options. Rules for
`prefers-color-scheme: dark` then match, and `light-dark()` gives its
second colour. An embedded SVG uses the same scheme.

The parser handles the `media` attribute on style elements and nested
`@media` rules. Queries are answered once, when the document is loaded.

* Types are `screen`, `print` and `all`. Conditions can be joined with
  `and`, `or`, `not`, `only` and commas.
* Width, height, aspect ratio and orientation are those of the document's
  root, before any scaling by the application.
* A picture has no reader to ask. Reduced motion matches, while hover,
  pointer and scripting are `none`. A rule with an unknown feature is
  left out, so keep a default style outside these rules.
* `@supports` answers for this renderer. A declaration counts when its
  property and value are both read, and `selector()` when the selector can
  match. The [conditions sample](../Samples.bundle/css-conditions.svg) has
  examples of both rules.

### What style sheets can use

* In the [series example](../Samples.bundle/css-series.svg),
  `stroke: var(--series)` reads the closest definition of `--series`.
  Names are case sensitive. The usual source order, specificity, inline
  declarations and `!important` determine the winner. Descendants inherit
  the computed value, so a new value for one property cannot change an
  alias computed on its parent.
* Supported presentation properties, label styles and shape dimensions
  can use nested fallbacks such as `var(--ink, var(--accent, #176d98))`.
  A cycle invalidates every member, including cycles through unused
  fallbacks. A [malformed reference](../Samples.bundle/css-computed.svg)
  such as `var(ink)` leaves the earlier declaration in force. A missing
  `var(--ink)` with no fallback wins the cascade, then computes to the
  inherited or initial value of the receiving property.
* CSS can set positions and dimensions on rectangles, circles, ellipses,
  images and foreign objects, as applicable. It can also set SVG viewport
  positions and root dimensions. Units resolve against the receiving
  element's font and viewport. These rules do not change gradient radii,
  filter bounds, text coordinate lists or resource URLs.
* [Selectors](../Samples.bundle/css-selectors.svg) include types, classes,
  IDs, attributes, all four combinators and escapes. The pseudo-classes are
  `:root`, `:empty`, `:is()`, `:where()`, `:not()` and those that count
  children or types, such as `:nth-last-of-type(2n+1)`.
* [`calc()`, `min()`, `max()` and `clamp()`](../Samples.bundle/css-calc.svg)
  work wherever their terms have one unit, or only absolute ones. Positions,
  dimensions and font sizes also accept a mixture such as
  `calc(100% - 20px)`.
* [Colours](../Samples.bundle/css-colors.svg) can use the functions of CSS
  Color 4 and 5, including `oklch()`, `color()` and `color-mix()`. A colour
  that sRGB cannot show is clipped to Display P3. Relative colours, the
  `a98-rgb`, `prophoto-rgb` and `rec2020` spaces and `currentColor` inside
  `color-mix()` are not read.
* `inherit`, `initial`, `unset` and `revert` win the cascade as
  [any other value does](../Samples.bundle/css-keywords.svg). SwiftDraw drops
  `revert-layer`, and `inherit` on a property that is not inherited, such as
  `opacity`. The next weaker declaration then applies.
* [Transforms](../Samples.bundle/transform-box.svg) take every function of
  CSS Transforms, with lengths and percentages. Those in space keep what they
  do to the plane, without perspective. `transform-box` and
  `transform-origin` set the reference box and the origin.
* `vector-effect: non-scaling-stroke` keeps
  [the width and dashes](../Samples.bundle/vector-effect.svg) of a stroke
  under any transform.

This subset does not implement CSS nesting, `@layer`, `:has()`, `env()`, the
separate `translate`, `rotate` and `scale` properties, `clip-path` shapes,
escaped property names or rebinding variables in a `use` shadow
tree. Filter primitives read `flood-color`, `flood-opacity`,
`lighting-color` and `color-interpolation-filters` from their attributes and
`style`, not from rules. See the
[rendered controls](../Tools/Corpus/Review/CSS/) and the
[parsing budget](ResourceLimits.md) for supported examples.

### Animated pictures

A picture shows what remains once its animations are over. Cards in README
files often start a line at `opacity: 0` and fade it in, so leaving the
animation out would hide the text. This goes further than the static mode of
[SVG 2](https://www.w3.org/TR/SVG2/conform.html#static-mode), which draws a
document as if it had no animations.

* A CSS animation counts when its fill mode keeps the last keyframe, and an
  `animate`, `animateTransform` or `set` element when `fill="freeze"` does.
  The [settled sample](../Samples.bundle/animation-settled.svg) has one of each.
* One that repeats forever or leaves nothing behind is not applied. An endless
  SVG animation supplies its first value where the element has none.
* Keyframes between the two ends, transitions and `animateMotion` are ignored.

### Choosing a viewport

`defaultViewport` supplies a reference size for percentage dimensions at the
root. For example, `width="50%"` and `height="25%"` in a 120 × 80 viewport
give `svg.size` of 60 × 20. A valid `viewBox` can supply missing dimensions
or determine one missing side from the aspect ratio. The viewport fills in
any dimensions still missing. Choose the final output size when drawing.

To preserve natural sizing where possible, try loading without a viewport
first and retry only for `SVG.ParseError.unresolvedSize`. Each supplied
viewport dimension must be positive and finite. An invalid viewport throws
`SVG.ParseError.invalidViewport`. Malformed input has a separate
`SVG.ParseError.invalidDocument` case.

### Choosing filter options

The file, bundle, data and XML initializers accept `SVG.Options` when loading.
The default is an empty option set. It renders supported filters and can
show the underlying artwork when a filter is unsupported.

- `.hideUnsupportedFilters` hides elements with unsupported filters.
- `.disableFilters` draws the artwork without applying the filters. It
  takes precedence when both options are set.

To retain expensive effects at a lower sampling resolution, set
`policy.maxFilterDownsamplingFactor = 4` before a checked draw or PDF export.
The renderer first tries its usual resolution. Only the offscreen buffers
can shrink to meet the filter work and memory limits. See
[filter resolution](ResourceLimits.md#filter-resolution) for tradeoffs and failure cases.

## Reviewing recovered content

SVG recovery can produce a usable drawing after skipping an element.
`SVG.Diagnostic` distinguishes unsupported markup, invalid elements, known
missing content, information, warnings and other errors. An element diagnostic
includes a name and optional source line and column. Messages and tag names can
contain private document data. Record `code` and `level` when collecting metrics.
The thread-safe `DiagnosticCounts` above stores only six counters. Supply a
separate one for each operation. A per-load callback overrides the global
log sink in that invocation.

When a skipped element was the only shape, a successful parse can still
leave the reader with a blank page. The example above checks
`hasDrawingCommands` only after an element was rejected. It keeps a
valid empty image and accepts a drawing that still has a usable shape.
The property scans the command list until the first stroke, fill, image,
gradient or filter composite. It skips state changes, clips and unused
definitions. No extra image buffer is allocated. A painting operation
can still be transparent, clipped or outside the viewport. Use visual
checks for the particular details that matter to your application.

Missing content is an explicit signal to consider an authored fallback.
For example, a missing label can change the meaning of a diagram. A
visible `<use>` whose target is missing or external also reports
`.missingContent`. Keep symbols in the same document and use a local
fragment such as `href="#save"`. An unused definition or a hidden
reference alone does not trigger this diagnostic. An empty
count cannot guarantee every SVG feature was honored. Scripts are outside
the static renderer, and [animations](#animated-pictures) only count for what
they leave behind. Embedded HTML support is deliberately
[limited to a label subset](ForeignObject.md). Font selection depends on
installed and embedded fonts. Inspect [text layout](SVGText.md) and
[filter behavior](FilterRendering.md) before setting a fidelity policy.

## Reading accessible text

Keep the author's surrounding alternative text when it supplies better context.
For a standalone graphic, `accessibilityLabel` prefers the root's
`aria-labelledby`, then `aria-label`, then its first direct `title`. The
`title` property always retains that original title. For additional detail,
`accessibilityDescription` prefers `aria-describedby`, then
`aria-description`, then the first direct `desc`. Empty alternatives and
ARIA descriptions identical to the label give way to the next source.
The final `desc` fallback remains available even if it repeats the title.
Present duplicate text only once.

For example, [this badge](../Samples.bundle/aria-status-label.svg) has the
document title “CI”, the spoken label “Build passed” and the description
“All 18 tests passed.” Each field is optional.

SwiftDraw supports a static subset of the
[SVG accessibility mappings](https://www.w3.org/TR/svg-aam-1.0/) and
[accessible name computation](https://www.w3.org/TR/accname-1.2/).
ID lists use bare, same-document IDs in author order. Each ID contributes
at most once per list. The first element with that ID wins. A target can
supply its own label or title, or text from `title`, `desc`, `text`,
`tspan`, `textPath` and inline links. A direct reference can name hidden
text. A root self-reference uses its own label or title. Computation
skips scripts, styles and foreign content. It does not follow chains of
references, evaluate CSS visibility or infer a name from the entire picture.

Each field contains up to 4,096 Unicode scalars including normalized spaces.
Each ID list considers at most 64 tokens and is ignored above 16 KiB.
Each list can examine up to 8,192 children for direct titles and another
8,192 for text, with a total of 16,384 input scalars across its targets.
ID matching and text processing count against the configured work limit.

Readers with an existing HTML or XML tree can use
`SVG.AccessibilityText(in:limits:name:attribute:childAt:)` to read
`title`, `label` and `description` without serializing the tree, parsing
it again or constructing a drawing. Pass the SVG root and accessors for
local names, attributes and children in document order. Return `.ignored`
for comments and non-SVG subtrees and `nil` after the last child. Limit
the original parse separately. The metadata scan uses the untrusted
limits by default and visits descendants for same-document ID references.

## Drawing an image

Use the checked drawing API for a bitmap destination. Allocate a bounded
context first. If you change its coordinate system, retain the original
transform so patterns use the same phase as other paint. For a freshly
created, bottom-up Core Graphics bitmap, the following draws a fitted image.

```swift
import CoreGraphics
import SwiftDraw

func paint(_ svg: SVG, into context: CGContext, size: CGSize) throws {
    let original = context.ctm
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    let factor = min(size.width / svg.size.width, size.height / svg.size.height)
    let target = CGRect(x: 0, y: 0, width: svg.size.width * factor, height: svg.size.height * factor)
    try context.draw(svg, in: target, baseCTM: original, limits: .untrusted)
}
```

Use one destination per concurrent job. Discard a destination if drawing
throws. Prefer the checked PDF export for vector reuse because some drawing
callbacks run while the PDF is finalized. Raster images, some masks,
filter effects and color glyphs can require pixel data inside a PDF.
Check [the resource policy](ResourceLimits.md) for per-operation budgets.
An application also needs to bound deferred work and retained images.

The convenience image APIs retain the upstream scale conventions. For
a 24 × 12 drawing, AppKit's `rasterize(with: nil, scale: 2)` returns a
deferred `NSImage` with a size of 48 × 24 points. For an intrinsic point
size of 24 × 12 use `NSImage(svg)` or pass scale 1. UIKit's
`rasterize(scale: 2)` returns a 24 × 12 point `UIImage` backed by 48 × 24
pixels. Specify the scale explicitly when comparing outputs on different
screens.

## Pixel art and PDF playback

On Apple platforms, direct drawing and generated Swift honor the inherited
[shape-rendering](https://www.w3.org/TR/SVG2/painting.html#ShapeRenderingProperty)
hint `crispEdges` on opaque, solid shapes with horizontal and vertical edges.
Quarter turns, reflections and axis-aligned scaling preserve the grid.
An explicit `auto` restores normal drawing.
`optimizeSpeed` and `geometricPrecision` currently use the default path.
The hint does not apply to text or raster images. It can eliminate seams where
two adjoining cells meet between pixels, as in [this heart](../Samples.bundle/crisp-heart.svg).

Quartz can expand hard edges to every pixel they touch. In a 24 × 24
icon this could turn a circle with an area of 284 square pixels into 324
filled pixels. Two separately translucent cells sharing an edge could darken
that edge twice. The [geometry control](../Samples.bundle/crisp-geometry.svg)
keeps curves, diagonal lines, rotated rectangles and translucent paint
smooth in both rows. Round stroke ends and non-miter joins also use normal
smoothing. For a faded grid, apply opacity to a group of opaque cells.

PDF preserves the geometry, but has no corresponding flag for the viewer.
For a page containing only crisp shapes, carry `svg.prefersCrispEdges` with
the data and apply the hint **when replaying** the page. Keep the graphics
state local to that page.

```swift
context.saveGState()
if svg.prefersCrispEdges { context.setShouldAntialias(false) }
context.drawPDFPage(page)
context.restoreGState()
```

For a mixed badge or a page with clipping, masks, patterns or filters,
the hint conservatively stays off at page level. A label should retain
smooth outlines. Use direct drawing for per-shape control in mixed artwork.

## Opacity and fractional edges

In [opacity-cells.svg](../Samples.bundle/opacity-cells.svg), the first two
pairs of rectangles should have matching edges. Quartz can clip a PDF
transparency group to the bounds of its painted content. At a fractional
edge this counts partial coverage twice. SwiftDraw applies the enclosing
opacity directly to a lone solid fill. Both PDF APIs, bitmap drawing and
generated Swift use the same rule. The checked path still charges the full
surface and work budgets.

The last pair overlaps. The two paints must composite together before the
group fades. Strokes, multiple paints, masks, filters, clips and isolated
or blended layers retain their groups. PDF viewers can still vary in
coverage at the edges of those groups.

## Reusing paint in diagrams

[Signal routing](../Samples.bundle/context-signal.svg) uses one connector
for two routes and one arrow for both ends. The route supplies the color
to the line through `context-fill`. The arrow then takes the line's stroke
through `context-stroke`. A use instance can also supply a gradient or
pattern. All three blocks in the bottom row sample a single ramp, including
the gaps between them.

SwiftDraw binds these [SVG 2 paints](https://www.w3.org/TR/SVG2/painting.html#SpecifyingPaint)
at each instance. A gradient across a connector continues into its arrow
in the connector's coordinates. The receiving element controls opacity.
Without a context element either keyword means no paint. A repeated first
point still lets the start marker face the first segment with a direction.

Measuring a shared ramp includes transformed geometry, text on paths and the
intrinsic dimensions of embedded pictures. The geometry pass stops at depth
32 or after 250,000 visits per document. When it cannot measure every child,
SwiftDraw reports a warning once and uses the geometry available. If the
entire box is unknown, an object-relative server uses the receiving shape's
box. A known box of zero width or height still disables an object-relative
server. User-space paints keep their coordinate system. Application resource
limits and cancellation still apply throughout this pass.

The [comparison notes](../Tools/Corpus/Review/Context.md) explain how to
check colors at individual vertices, distinguish missing text from underline
placement, and calculate the tile period in a transformed group.

## Maintaining the fork

1. Keep the original zlib notices. Mark changes in altered files. Keep the
   original author and the upstream commit ancestry when incorporating updates.
2. Fetch tags from `https://github.com/swhitty/SwiftDraw.git` under a separate
   upstream remote. Compare changes against the last integrated upstream
   commit. Merge in an isolated checkout and check the licensing of new fixtures.
3. Run the [macOS checks](#running-the-macos-tests-locally) and the
   [mobile suite](#mobile-regression-run) on all three simulators.
   Run strict Swift formatting and lint checks on changed Swift sources.
   For rendering changes add a minimal sample, a semantic assertion and
   a test that would fail on the previous implementation.
4. Run the [offline corpus](../Tools/Corpus/README.md) and the complete sample
   bundle at multiple scales. Check both direct drawing and PDF playback.
   Review any new missing ink, failed element checks, blank images, or
   increased memory and time. Keep [before-and-after evidence](../Tools/Corpus/Review).
5. Publish the validated fork revision and update a client's package
   manifest and lockfile together. Verify that a clean application checkout
   can resolve the revision without a local path override.

On Mac, set the installation example above to that published revision,
then run `python3 -B Tools/Documentation/check.py` from the repository
root. This builds a temporary client using the package and product
entries in this guide. It checks the resolved commit, the pixels drawn
by both guides, the PDF size and replay, and the error for skipped
content. SwiftPM may need network access to resolve the published package.

### Running the macOS tests locally

For hosted builds, use a [macOS 26 runner](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md)
and serialize the jobs. Check Debug with Xcode 26.2 and 26.6. Use the
default Xcode for the Release product, optimized tests and a separate
Debug run with coverage enabled. Export LCOV for SwiftDraw and SwiftDrawDOM.
Run the simulator checks separately before publishing.

On a local Mac, select Xcode through `DEVELOPER_DIR` if needed and run the
tests in both configurations. Use a separate build directory for the
optimized test product so an ordinary Release build stays independent.

```sh
swift --version
swift test -j 2
swift test -c release -j 1 --scratch-path .build/optimized-tests -Xswiftc -enable-testing
swift build -c release -j 2
```

### Checking compatibility with upstream

Compare modules built with the same toolchain and SDK. Set `upstream` and
`fork` to the two directories containing `SwiftDraw.swiftmodule`. Use the
Release product directories on Mac, or their `Modules` subdirectories
depending on SwiftPM. Set `baseline` to a new JSON path outside either tree.

```sh
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun swift-api-digester -dump-sdk -module SwiftDraw -sdk "$sdk" \
    -I "$upstream" -avoid-tool-args -avoid-location -o "$baseline"
xcrun swift-api-digester -diagnose-sdk -compiler-style-diags \
    -module SwiftDraw -sdk "$sdk" -I "$fork" -baseline-path "$baseline"
```

Repeat with the two `Debug-iphonesimulator` product directories after the
[mobile runs](#mobile-regression-run). Select the `iphonesimulator` SDK
and pass `-target arm64-apple-ios15.0-simulator` to both invocations on
Apple silicon. Check the dumps and diagnostics even when the tool exits
successfully. A module import failure can leave an empty declaration list.
Swap the directories as a control. The check should then report the new
public APIs as missing.

For [`fde96e2`](https://github.com/bbdev-codex/SwiftDraw/tree/fde96e299ac31d9fb15414b4755aed52b3dfafd1),
the digester found no removals or breaking changes against either
upstream `0.31.0` or [`987b005`](https://github.com/bbdev-codex/SwiftDraw/tree/987b005a813364f01a53518a9b32ccfa166a281a)
in either SDK. The only public addition since `987b005` is
`SVG.Options.printMedia`. The reverse comparisons produced 27 and 1
diagnostics respectively in each SDK. Here are the counts of distinct
combinations of `usr`, `declKind` and `printedName` under `ABIRoot`.

| Module | Upstream | `987b005` | `fde96e2` | Removed |
| --- | ---: | ---: | ---: | ---: |
| macOS | 220 | 349 | 350 | 0 |
| iOS Simulator | 227 | 356 | 357 | 0 |

A Swift 6 client also compiled against all three revisions on both platforms.
It used the XML, data and file initializers both directly and as function
values with options. On Mac it exercised the shared cache and verified
both PNG and PDF signatures and image sizes at multiple scales. These
checks cover the public declarations and typical source uses. They do
not guarantee binary compatibility or identical rendering.

### Mobile regression run

The shared SwiftDraw scheme includes both SwiftDrawTests and SwiftDrawDOMTests.
Run it once per dedicated simulator, in sequence, on iPhone 18 Pro,
iPad Pro 11-inch (M5) and iPhone Duo. Use Xcode with the corresponding
simulator runtimes installed. Find each identifier with
`xcrun simctl list devices available`. Set `UDID` to the full identifier
of the booted simulator and run from the package root. The command checks
CoreSimulator first and keeps the SDK and destination explicit. A single
test runner avoids concurrent Core Text lookups from multiple test hosts.
Use simulators exclusively for mobile testing.

```sh
set -eu
: "${UDID:?Set UDID to a dedicated iOS simulator}"
xcrun simctl list devices booted --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
if not any(d["udid"] == sys.argv[1] and d.get("isAvailable") and d["state"] == "Booted"
           for runtime, group in devices.items() if ".SimRuntime.iOS-" in runtime for d in group):
    sys.exit("Expected a booted iOS simulator")' "$UDID"
xcodebuild -scheme SwiftDraw -configuration Debug -sdk iphonesimulator \
    -destination "platform=iOS Simulator,id=$UDID" \
    -derivedDataPath "$PWD/.build/ios-tests" -jobs 1 \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 test
```

Include a mobile run when changing [font selection and text](SVGText.md).
The alias used for Times, the installed fonts and the available ligatures
can differ from macOS even with the same SDK release.
