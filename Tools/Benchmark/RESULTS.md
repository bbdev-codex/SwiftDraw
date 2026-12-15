# SwiftDraw performance on macOS

We measured upstream [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [c94a862](https://github.com/bbdev-codex/SwiftDraw/tree/c94a8622478cae95fa14fc007a57ad7cd29f8820)
on the same Apple M2 with 24 GiB, macOS 27.2.1, Xcode 27.2 and Swift 6.4.2.
The largest reductions in time to first draw were on the embedded font
and PNG samples. International text required more work and memory.
Most small icons and diagrams had similar drawing times.

## How to read the measurements

Every cell gives upstream → fork. Times are milliseconds. The optimized
[client](main.swift) reads the input before timing, constructs a fresh
SVG, draws it twice at 1,024 pixels on the long edge and creates a PDF.
Each side had three process launches per drawing, 16 iterations each.
First parse + draw is the median of three first iterations. The next
four columns are medians of the 45 remaining iterations. Peak MiB is
the median high-water mark across the three processes. Small changes
can reflect system load. Use the [method and commands](README.md) and
[raw samples](measurements-c94a862.json) to repeat the comparison. The
[preceding run](measurements-c156ca7.json) predates the mask, blend, filter
and nested viewport changes. The [earlier measurements](measurements-15967f1.json)
predate the changes to family matching and work limits.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 4.223 → 4.503 | 0.184 → 0.207 | 0.541 → 0.559 | 0.541 → 0.566 | 0.155 → 0.164 | 15.078 → 15.438 |
| p5.js.svg | 99.944 → 92.603 | 86.732 → 79.185 | 8.001 → 7.924 | 7.883 → 7.846 | 5.464 → 5.487 | 24.750 → 25.734 |
| bike.svg | 23.637 → 19.220 | 17.226 → 12.634 | 2.059 → 2.054 | 2.019 → 1.990 | 1.990 → 2.017 | 18.219 → 18.547 |
| base64-image.svg | 53.250 → 15.733 | 7.107 → 3.504 | 7.773 → 6.872 | 6.533 → 6.554 | 4.176 → 4.195 | 54.469 → 50.969 |
| marker-mid-chart.svg | 6.189 → 6.259 | 1.442 → 1.517 | 0.747 → 0.743 | 0.713 → 0.711 | 0.393 → 0.393 | 15.734 → 15.938 |
| filter-feDropShadow.svg | 11.002 → 11.500 | 0.481 → 0.494 | 6.515 → 6.842 | 6.508 → 6.860 | 2.157 → 2.202 | 20.016 → 19.688 |
| font-weight.svg | 176.720 → 66.740 | 165.546 → 57.684 | 1.628 → 1.622 | 1.588 → 1.570 | 2.545 → 2.530 | 21.953 → 20.484 |
| badges/coverage.svg | 8.727 → 9.356 | 0.612 → 0.693 | 0.460 → 0.477 | 0.449 → 0.458 | 0.643 → 0.651 | 16.734 → 16.938 |
| diagrams/graphviz.svg | 11.499 → 11.123 | 2.689 → 2.671 | 0.818 → 0.818 | 0.773 → 0.773 | 0.840 → 0.840 | 17.281 → 17.250 |
| publication/chart.svg | 14.624 → 14.891 | 2.249 → 2.336 | 4.252 → 4.280 | 4.270 → 4.166 | 1.183 → 1.176 | 19.219 → 19.688 |
| text/international.svg | 16.127 → 23.190 | 1.475 → 3.943 | 1.363 → 1.813 | 1.362 → 1.621 | 1.859 → 3.086 | 24.484 → 28.891 |
| visual/filters.svg | 19.237 → 20.346 | 0.575 → 0.609 | 14.420 → 14.851 | 14.377 → 14.818 | 6.577 → 3.803 | 21.953 → 22.328 |

## Explaining the changes

- **Embedded PNG.** In the [earlier run](measurements-9dc19d8.json)
  PDF export took 6.62 ms on the fork and 4.08 ms on upstream.
  Isolated Core Graphics draws reproduced the difference when we disabled
  image caching for the ImageIO property request. An unreadable stream
  could also return a seemingly valid image. The fork now permits
  [caching](https://developer.apple.com/documentation/imageio/kcgimagesourceshouldcache),
  [defers decoding](https://developer.apple.com/documentation/imageio/kcgimagesourceshouldcacheimmediately)
  through the pixel and byte checks, then requests the rows once.
  The provider check caught [four damaged controls](../Corpus/RESULTS.md#revision-15967f1).
  Warm parse took 3.50 ms on the valid sample, up from 2.39 ms in that
  earlier fork run. Upstream took 7.11 ms on this run. Export was within
  0.02 ms of the paired upstream measurement with the same 25,199-byte PDF. A temporary read can still
  increase the peak working set for large frames.
- **International text.** Upstream lost three color glyphs and clipped
  parts of the right-to-left labels. The fork passes all eight
  [region checks](../Corpus/regions.json) on this input. Its PDF grew from
  24,092 to 67,801 bytes. Color and alpha streams for the three extra
  glyphs account for 42,237 of those 43,709 additional bytes.
- **Embedded font.** First parse and draw fell by about 110 ms. Most
  of the change is in parsing. The median subsequent draw and the size
  of the 34,478-byte PDF were effectively unchanged.

The [font controls](../Corpus/RESULTS.md#revision-c156ca7) compare the
shapes of labels with alternate spellings of a family name. A color or
coverage test alone missed seven font substitutions in the previous run.

These results exercise the public API common to the two revisions.
The checked parser and bounded PDF exporter have additional work.
Applications should measure their own cache, layout, onscreen display
and main-thread time. See [the visual report](../Corpus/RESULTS.md)
for omissions and disagreements with both reference engines.
