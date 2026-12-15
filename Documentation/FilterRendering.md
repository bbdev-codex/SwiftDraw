# Native filter rendering

SwiftDraw resolves each SVG filter into a graph of primitives in the element's user space.
When the result depends on a bitmap, Core Graphics draws the filtered content into a bounded offscreen surface. The rest
of the page can keep vector geometry in a PDF. A regression test replays a PDF at 16× and
checks both a lit surface and a neighbouring one-eighth-unit stripe.

## Rendering choices

- A standalone [`feFlood`](https://www.w3.org/TR/filter-effects-1/#feFloodElement)
  fills a rectangle the size of its primitive subregion. Once the filter graph has
  discarded unused branches, a single flood needs no source image. Core Graphics
  fills the intersection with the filter region once. The rectangle stays vector
  on PDF pages and uses the normal geometry and visible paint budget. This also
  preserves [rules between two pixel centres](../Samples.bundle/filter-flood-hairlines.svg).
  A flood that feeds another operation still participates in the bitmap graph.
- `feImage` accepts a local element reference or an embedded raster or SVG data URL.
  For a child SVG the unclipped primitive subregion supplies the viewport. Its
  `preserveAspectRatio` on `feImage` determines alignment and fitting. The child has
  its own styles, IDs and fonts. It keeps the caller's language preferences, byte
  and rendering budgets, and reference depth even when an `image` and a filter
  refer to one another through several embedded documents. External files and
  network addresses never load. When a filter requires an unavailable external
  image, unresolved fragment or malformed data URL, it paints transparent black
  for that primitive and reports `.missingContent` without the address. Disabled
  filters, unused primitives, empty subregions and cycles do not trigger this report.
- Gaussian blurs default to linear light. Mixed colours use floating-point planes to
  preserve dark shades and avoid dark bands between complementary colours. Explicit
  `color-interpolation-filters="sRGB"` uses the encoded components. When all downstream
  readers use only alpha, as in a drop shadow, the blur can skip colour conversion.
  A second reader that consumes colour keeps the full calculation.
- `feTile` repeats the input primitive's clipped subregion from its own origin in both
  directions. Its output defaults to the filter region. A screen clip can hide the
  source while other copies remain visible. Integral periods use row copies. Fractional
  and transformed periods map each destination pixel centre back into user space.
- `feDiffuseLighting` and `feSpecularLighting` use alpha as a height field, including
  one-sided Sobel derivatives at edges and corners. The first distant, point or spot
  light wins. Missing lights produce a transparent result. The diffuse result is opaque.
  Specular coverage equals the strongest colour component. Lighting calculations take
  place in the primitive's requested colour space.
- A [spot light](https://www.w3.org/TR/filter-effects-1/#elementdef-fespotlight)
  with negative `specularExponent` increases the light strength away from the beam axis.
  In `filter-spot-focus.svg` a focus of −1 exactly cancels the diffuse falloff on the
  flat left disc. The right disc uses the default focus of 1. A separate exponent on
  `feSpecularLighting` controls the highlight. The renderer combines opposing exponents
  in logarithmic space so even very large powers can cancel.
- The default lighting kernel reads adjacent bitmap pixels. Explicit `kernelUnitLength`
  follows the element transform, with bilinear interpolation for fractional positions.
  Light coordinates in `objectBoundingBox` use the box origin, dimensions and normalized
  diagonal for the Z axis. The numeric `surfaceScale` controls the height independently.
- `feMorphology` rounds the transformed radius down to a whole-pixel neighbourhood.
  A vector layer containing an active erosion or dilation uses the page grid for
  all its primitives, subject to the usual surface limits. With extra samples,
  a fractional radius can pick up another row or column and interpolation can
  reveal paint under an opaque edge. The [edge tests](../SwiftDraw/Tests/Renderer/FilterMorphologyDrawingTests.swift)
  check all four edges in a direct bitmap and a PDF replayed at page resolution.
- `feConvolveMatrix` uses pixel spacing by default. A PDF page has no physical pixel
  grid, so the renderer uses one page unit before its internal antialiasing oversample.
  Set `kernelUnitLength` for a distance in user or bounding-box units that follows the
  artwork during scaling, rotation and skew. The renderer combines the bilinear sampling
  weights with the kernel once. Even tiny spacing requires no resampled image.
  [Filter Effects §9.9](https://www.w3.org/TR/filter-effects-1/#elementdef-feconvolvematrix)
  and the [editor’s draft](https://drafts.csswg.org/filter-effects-1/#elementdef-feconvolvematrix)
  specify that a coefficient count different from the product of the orders passes the
  primary input through. This includes a missing or empty list. SwiftDraw preserves a
  named input or `SourceAlpha`, clips the result to the primitive subregion and keeps its
  result name for downstream effects. Invalid orders, out-of-range targets and malformed
  numbers remain transparent. A zero divisor selects the same default as an omitted
  divisor, the coefficient sum or one when that sum is zero.
- [`feDisplacementMap`](https://www.w3.org/TR/filter-effects-1/#elementdef-fedisplacementmap)
  reads the selected straight channels of `in2` in the requested colour space. A
  half-transparent red map moves artwork by the same distance as opaque red when the
  red and green channels control displacement. Alpha selectors use the opacity as given.
  The default scale is zero. Positive and negative scales follow both axes of the
  primitive coordinate system through rotation, skew and reflection. The source keeps
  its premultiplied colours. Fractional positions interpolate up to four pixels, with
  transparent black outside the image. A flat map reduces to a single offset.

These choices follow [Filter Effects Module Level 1](https://www.w3.org/TR/filter-effects-1/).
See [Resource limits](ResourceLimits.md) for scratch storage, weighted work and cancellation.

The `filter-linear-skew-budget.svg` example keeps the upper lights in sRGB
and offsets the lower lights after a linear-light blur. Checking both pairs and
the clear band between them detects a lost branch or a transform error. At
400 × 400 points a PDF can fit the untrusted work allowance by dropping its
optional filter oversample. The page dimensions and the blur coordinates stay
unchanged. For larger effects see the sampling policy in [Resource limits](ResourceLimits.md).

## Reproducing the checks

The offline samples include `filter-linear-blur.svg`, `filter-chart-shadow.svg`,
`filter-feTile.svg`, `filter-lighting.svg`, `filter-kernel-spacing.svg`, `filter-convolution-fallback.svg` and
`filter-displacement.svg`. In the last example the two teal bars fit the outlined
slots. The tests also check partial clips, mirrored transforms, subpixel tile periods,
colour values and resource boundaries.

```sh
swift test -j 1 --filter 'Filter.*Tests|LinearLightBlurTests|SVGCheckedDrawingTests'
```

The [corpus instructions](../Tools/Corpus/README.md) describe the pinned resvg 0.51.0
fixtures and comparison tools. After acquiring the corpus, run the filter subset with
the sibling reference PNGs at 2×.

```sh
diff_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-diff
"$diff_tool" --resvg --resvg-png sibling --scale 2 --jobs 1 \
    --out .build/filter-reference-2x .build/corpus-inputs/resvg/tests/filters
```

### Targeted results

The initial comparison identified 27 filter cases for which the references agreed
within 1% and both differed from SwiftDraw by at least 1%. The table summarizes only
that group. It uses WebKit 22625.2.8.11.9 and resvg 0.51.0 on macOS at 2×. Each entry
is the mean per-file percentage of ink pixels over the comparison threshold, before
and after the fixes. The tool applies a small blur and a channel tolerance of 32/255.
Zero means no differences beyond that threshold.

| Cases | Count | WebKit before | WebKit after | resvg before | resvg after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Default colour space and merged blurs | 4 | 4.93% | 1.09% | 3.79% | 0.00% |
| Repeating tiles | 3 | 68.78% | 0.00% | 69.54% | 0.32% |
| Diffuse and specular lighting | 20 | 77.47% | 0.06% | 76.56% | 0.00% |
| All selected cases | 27 | 65.76% | 0.21% | 65.00% | 0.04% |

All 27 matched resvg within 1%. Twenty-five also matched WebKit. The remaining two
were `feMerge/color-interpolation-filters=linearRGB` and `feMerge/complex-transform`.
The blur, chart, tiling and lighting samples passed both reference thresholds at 1× and 3×.
The chart sample also passed at 2×.

Additional probes showed disagreement between engines about point and spot lights
in bounding-box units. SwiftDraw placed the highlights with WebKit. For skewed point
and spot lighting, residual differences clustered along the edges of the filter
region. Fractional tile periods at 1× and 3× also produced differences between engines.
Inspect phase, coverage and clipping on these cases alongside the pixel score.

### Convolution and PDF replay

In `filter-kernel-spacing.svg`, the filtered upper row and translated lower row must
align. At 2× SwiftDraw matched WebKit. The resvg image moved the upper row by three
bitmap pixels, which is half the authored distance at this resolution. The coefficient
count and divisor corrections left the PNGs of this sample and five external
convolution fixtures byte-identical. These covered wrap, wrapping a kernel wider
than its target, preserving alpha and two asymmetric targets. Large differences
between references on the oversized wrap case predate this change.

The bottom-right cell in `filter-feConvolveMatrix.svg` deliberately supplies four
coefficients for a 3 × 3 kernel. Its red source should remain visible. WebKit hides
that cell. In `filter-convolution-fallback.svg`, the first bar uses a named, shifted
input and the second divides a single weight by its default sum. Both should align
with the third bar. Both samples scored 0.00% against resvg at 2×. Correcting the
red cell changed the discrepancy on the original sample from 20.79% to 0.00%
against resvg and from 17.00% to 32.87% against WebKit. The checks in
`Tools/Corpus/filter-regions.json` cover the cell, bar interiors and the space
vacated by the shift.

At a 600×400 page and output size, the PDF replay discrepancy for the existing
convolution sample fell from 8.61% to 0.00% on white and from 5.16% to 0.00% on black.
The largest change was the asymmetric shift in the lower left. All five new samples
also passed direct versus PDF comparison at 2× on both backgrounds. Use explicit
kernel units for predictable spacing when a page will be replayed at different scales.

### Spot light focus

At 2×, `filter-spot-focus.svg` differed from resvg by 0.51% and WebKit by 29.21%.
The pinned resvg case `feSpotLight/specularExponent=-10` differed by 1.34% from
its reference PNG. The differing pixels followed the diagonal cutoff between the
illuminated plane and the unlit area. SwiftDraw evaluates the beam at pixel centres.
[WebKit](https://github.com/WebKit/WebKit/blob/main/Source/WebCore/platform/graphics/filters/SpotLightSource.cpp)
clamps the focus to the range 1–128. The two renderers therefore differ across
the illuminated interior on the negative focus examples.

### Displacement

The uniform and semi-transparent map cases from resvg, together with the local
displacement sample, scored 0.00% against resvg at 1×, 2× and 3×. All four
[colour checks](../Tools/Corpus/filter-regions.json) passed at each scale. At 2×
WebKit shifted two edges of the local sample by one point. In a separate test
with a 64×32 bounding box, `scale=".5"` and a red map, SwiftDraw moved the shape
16 units left and 8 down. WebKit moved it 16 left and 7 down. The resvg output
moved it 12 units on both axes. SwiftDraw applies the width and height separately.

```sh
diff_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-diff
for scale in 1 2 3; do
    output=".build/filter-regions-${scale}x"
    "$diff_tool" --resvg --jobs 1 --scale "$scale" --out "$output" \
        Samples.bundle/filter-displacement.svg Samples.bundle/filter-feConvolveMatrix.svg \
        Samples.bundle/filter-convolution-fallback.svg
    "$diff_tool" check Tools/Corpus/filter-regions.json "$output"
done
```
