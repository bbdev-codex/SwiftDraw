# SVG drawing and native PDF replay

These unmodified PNGs show how the same authored artwork looks in a
direct bitmap and after exporting and reopening a PDF. The examples
use SwiftDraw `8ba0bbe` on macOS 27.2.1 except where a different revision
is listed. Select any image to inspect it at full size. The
[license](../../../LICENSE.txt) covers the examples, which were authored
for this fork.

See the [workflow](../README.md#comparing-native-pdf-output-with-direct-drawing)
and [measurements](../RESULTS.md#revision-8ba0bbe). The tests composite
each transparent native image over white and black. Viewers may show
a different background.

## [Pattern origin](../../../Samples.bundle/pattern-offset-panel.svg) at 2×

The amber stripe belongs at the top of each tile. At `024aff1` the native
bitmap and page both reversed the tiles. Comparing them with each other
gave a perfect score, yet both failed 13 of the 16 [pattern checks](../pattern-regions.json).
Saving the coordinate system before flipping the page restored all 16.

| Earlier PDF | Current direct bitmap | Current PDF |
|---|---|---|
| [![Pattern origin, earlier PDF](before/pattern-offset-panel.png)](before/pattern-offset-panel.png) | [![Pattern origin, current bitmap](direct/pattern-offset-panel.png)](direct/pattern-offset-panel.png) | [![Pattern origin, current PDF](pdf/pattern-offset-panel.png)](pdf/pattern-offset-panel.png) |

## [Opacity across gradients](../../../Samples.bundle/gradient-alpha-overlay.svg) at 2×

The blue badge should show through the shine. The two ramps start
transparent and the glow fades towards its rim. With the `0c36539`
renderer the page passed 4 of the 20 [paint checks](../paint-regions.json).
The current bitmap and replay each pass all 20.

| Earlier PDF | Current direct bitmap | Current PDF |
|---|---|---|
| [![Opacity across gradients, earlier PDF](before/gradient-alpha-overlay.png)](before/gradient-alpha-overlay.png) | [![Opacity across gradients, current bitmap](direct/gradient-alpha-overlay.png)](direct/gradient-alpha-overlay.png) | [![Opacity across gradients, current PDF](pdf/gradient-alpha-overlay.png)](pdf/gradient-alpha-overlay.png) |

## [Mask edges](../../../Samples.bundle/mask-device-bounds.svg) at 1×

Look at the bottom row of the green ring. The padded mask in `4bfa22c`
reduced the opacity there from 204 to 147 on a 0–255 scale. Using
pixel-aligned bounds for this mask restored the edge. Replay now passes
all 33 [mask checks](../mask-regions.json), up from 27.

| Earlier PDF | Current direct bitmap | Current PDF |
|---|---|---|
| [![Mask edges, earlier PDF](before/mask-device-bounds.png)](before/mask-device-bounds.png) | [![Mask edges, current bitmap](direct/mask-device-bounds.png)](direct/mask-device-bounds.png) | [![Mask edges, current PDF](pdf/mask-device-bounds.png)](pdf/mask-device-bounds.png) |

## [Convolution fallback](../../../Samples.bundle/filter-convolution-fallback.svg) at 2×

The top bar uses a named input with an invalid coefficient count.
The middle bar uses a zero divisor. Both should align with the bottom
bar. [Filter rendering](../../../Documentation/FilterRendering.md#convolution-and-pdf-replay)
explains why the browser result differs here. The reference images
were drawn on white with WebKit 22625.2.8.11.9 and resvg 0.51.0.

| Direct bitmap | Replayed PDF | WebKit | resvg |
|---|---|---|---|
| [![Convolution fallback, direct](direct/filter-convolution-fallback.png)](direct/filter-convolution-fallback.png) | [![Convolution fallback, pdf](pdf/filter-convolution-fallback.png)](pdf/filter-convolution-fallback.png) | [![Convolution fallback, webkit](webkit/filter-convolution-fallback.png)](webkit/filter-convolution-fallback.png) | [![Convolution fallback, resvg](resvg/filter-convolution-fallback.png)](resvg/filter-convolution-fallback.png) |

## [Default convolution spacing](../../../Samples.bundle/filter-feConvolveMatrix.svg)

Look at the checkerboard in the lower left at 1×. The kernel moves it three
pixels in a bitmap or three PDF points on a page. This example has a
600 × 400 point page and a 300 × 200 pixel output. The same shift covers
half the distance in replay. The red rectangle at the lower right is
present in both images. See the [spacing experiment](../RESULTS.md#convolution-spacing).

| Direct bitmap | Replayed PDF |
|---|---|
| [![Default convolution spacing, direct](direct/filter-feConvolveMatrix.png)](direct/filter-feConvolveMatrix.png) | [![Default convolution spacing, pdf](pdf/filter-feConvolveMatrix.png)](pdf/filter-feConvolveMatrix.png) |

## Harbor lights

At 2× the [skewed lights](../../../Samples.bundle/filter-linear-skew-budget.svg)
should keep their red and blue centres. Look for a brighter purple join
in the lower row, where the colours mix in linear RGB. The clear band
between rows must remain transparent. At `e67ff0e` the bitmap and the
400 × 400 point PDF each pass the [eight checks](../filter-page.json).
See the [measurements at three scales](../RESULTS.md#checking-the-skewed-merge).

| Direct bitmap | Replayed PDF |
|---|---|
| [![Harbor lights, direct](direct/filter-linear-skew-budget.png)](direct/filter-linear-skew-budget.png) | [![Harbor lights, PDF](pdf/filter-linear-skew-budget.png)](pdf/filter-linear-skew-budget.png) |
