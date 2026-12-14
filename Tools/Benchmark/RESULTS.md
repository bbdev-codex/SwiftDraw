# SwiftDraw performance on macOS

We measured upstream [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [15967f1](https://github.com/bbdev-codex/SwiftDraw/tree/15967f1795add9a45291ea22bbeae2df154abb9e)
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
[raw samples](measurements-15967f1.json) to repeat the comparison.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 4.877 → 4.851 | 0.177 → 0.184 | 0.509 → 0.512 | 0.496 → 0.501 | 0.142 → 0.146 | 15.109 → 15.438 |
| p5.js.svg | 99.356 → 91.576 | 87.011 → 79.871 | 7.908 → 8.079 | 7.736 → 7.787 | 5.347 → 5.357 | 24.766 → 26.250 |
| bike.svg | 23.284 → 18.500 | 17.134 → 12.690 | 2.021 → 2.018 | 1.967 → 1.965 | 1.977 → 1.956 | 18.219 → 18.547 |
| base64-image.svg | 60.660 → 15.529 | 7.065 → 2.884 | 7.799 → 6.822 | 6.507 → 6.484 | 4.106 → 4.138 | 54.516 → 51.109 |
| marker-mid-chart.svg | 6.464 → 6.558 | 1.468 → 1.548 | 0.749 → 0.734 | 0.724 → 0.710 | 0.399 → 0.390 | 15.734 → 16.000 |
| filter-feDropShadow.svg | 11.712 → 11.914 | 0.506 → 0.503 | 6.775 → 6.850 | 6.639 → 7.027 | 2.174 → 2.304 | 20.078 → 19.859 |
| font-weight.svg | 177.478 → 68.221 | 166.357 → 57.772 | 1.664 → 1.651 | 1.590 → 1.620 | 2.602 → 2.618 | 22.281 → 20.547 |
| badges/coverage.svg | 8.901 → 9.385 | 0.620 → 0.696 | 0.459 → 0.466 | 0.445 → 0.451 | 0.639 → 0.640 | 16.750 → 16.938 |
| diagrams/graphviz.svg | 11.904 → 11.337 | 2.688 → 2.616 | 0.820 → 0.808 | 0.774 → 0.778 | 0.846 → 0.837 | 17.344 → 17.641 |
| publication/chart.svg | 15.008 → 15.425 | 2.232 → 2.355 | 4.204 → 4.251 | 4.163 → 4.199 | 1.169 → 1.172 | 19.266 → 19.672 |
| text/international.svg | 16.593 → 22.603 | 1.482 → 3.857 | 1.346 → 1.788 | 1.335 → 1.606 | 1.841 → 3.037 | 24.484 → 28.984 |
| visual/filters.svg | 19.352 → 20.336 | 0.585 → 0.615 | 14.392 → 14.843 | 14.297 → 14.803 | 6.570 → 3.673 | 21.922 → 23.406 |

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
  On the valid sample warm parse costs about 0.50 ms more than in that
  earlier fork run. Export is back within 0.04 ms of the paired upstream
  measurement, with the same 25,199-byte PDF. A temporary read can still
  increase the peak working set for large frames.
- **International text.** Upstream lost three color glyphs and clipped
  parts of the right-to-left labels. The fork passes all eight
  [region checks](../Corpus/regions.json) on this input. Its PDF grew from
  24,092 to 67,801 bytes. Color and alpha streams for the three extra
  glyphs account for 42,237 of those 43,709 additional bytes.
- **Embedded font.** First parse and draw fell by about 109 ms. Most
  of the change is in parsing. The median subsequent draw and the size
  of the 34,478-byte PDF were effectively unchanged.

These results exercise the public API common to the two revisions.
The checked parser and bounded PDF exporter have additional work.
Applications should measure their own cache, layout, onscreen display
and main-thread time. See [the visual report](../Corpus/RESULTS.md)
for omissions and disagreements with both reference engines.
