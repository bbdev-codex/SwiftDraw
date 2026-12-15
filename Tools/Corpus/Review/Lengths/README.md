# An arrow needs a shaft

An arrowhead and a ruler can survive a missing rectangle. The top left
arrow uses numbers. The other seven use CSS units for the shaft. Read the
[unit key and checks](../../LengthUnits/) from left to right.

| [Before, 4a7b390](https://github.com/bbdev-codex/SwiftDraw/tree/4a7b390) | [After, 1841cff](https://github.com/bbdev-codex/SwiftDraw/tree/1841cff) |
| --- | --- |
| ![Just one of the eight arrows has a shaft](before.png) | ![All eight arrows have a blue shaft and an orange tip](after.png) |
| **resvg 0.51.0** | **WebKit 22625.2.8.11.9** |
| ![The same seven shafts are missing](resvg.png) | ![WebKit draws all eight arrows](webkit.png) |

These are the original 2× PNGs from `swiftdraw-diff report` on macOS
27.2.1. The tool compares images over white. With its default blur and
channel threshold of 32 the old CLI scored **0% difference from resvg**.
Seven missing shafts account for all 14 failed checks. Every tip passed.
WebKit and the revised CLI agree at that threshold at all three scales.

| Arrow checks at each of 1×, 2× and 3× | CLI | Native drawing | PDF playback | WebKit | resvg |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before | 10/24 | 10/24 | 10/24 | 24/24 | 10/24 |
| After | 24/24 | 24/24 | 24/24 | 24/24 | 10/24 |

## A mixed verdict on nine bars

In [this drawing](../../../../Samples.bundle/document-lengths.svg) every
row must cover the same area. Each column has one numeric control, one
dash and one rectangle inside a scaled viewport. Each bar spans 48 × 16
units. The bars must cover 24% of the page and leave no red guides visible.

| Before | After |
| --- | --- |
| ![Two rows of exposed red guides](bars-before.png) | ![Three rows of equal blue bars](bars-after.png) |

At 2× the revised CLI reduced its difference from WebKit from 23.09% to
0%. Its difference from resvg increased from 0.93% to 22.95%. The three
numeric controls are the only bars for which resvg passed the
[area checks](../../document-regions.json). The CLI, native drawing, PDF
playback and WebKit each passed all 11 checks at all three scales.
The other 270 sample classifications were unchanged against `4a7b390`.
For reproduction use [the sample guide](../../README.md#running-all-sample-checks-together)
and [the ruler commands](../../LengthUnits/#measuring-svg-lengths-with-a-ruler).
For the earlier build, run the same input files and checks with the
earlier CLI and PDF tools.

## Geometry and limits

[SVG 2 §8.9](https://www.w3.org/TR/SVG2/coords.html#Units) defines
percentage bases, including the normalized diagonal. By contrast, the
[viewport units](https://www.w3.org/TR/css-values-4/#viewport-relative-lengths)
use the outer viewport. A nested `viewBox` changes the local percentage
basis. Compute the font at the declaration, keep the document's root
font for `rem` and inherit a computed stroke width. The parser uses the
[CSS metric fallbacks](https://www.w3.org/TR/css-values-4/#font-relative-lengths)
for lengths when it cannot measure a glyph. A different typeface can
change a browser's results. The raw unit checks and the text shaper
exercise different parts of that behavior.
