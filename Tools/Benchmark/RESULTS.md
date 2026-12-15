# SwiftDraw performance on macOS

We measured upstream [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [fd17514](https://github.com/bbdev-codex/SwiftDraw/tree/fd175146a0bec0939de4cfc1b690f703f1153186)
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
[raw samples](measurements-fd17514.json) to repeat the comparison. The
[preceding run](measurements-c94a862.json) predates the changes to text layout
and accessibility. The [c156ca7 run](measurements-c156ca7.json) predates
the mask, blend, filter and nested viewport changes.
The [earlier measurements](measurements-15967f1.json)
predate the changes to family matching and work limits.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 5.877 → 6.261 | 0.217 → 0.232 | 0.640 → 0.638 | 0.616 → 0.617 | 0.175 → 0.176 | 15.516 → 16.172 |
| p5.js.svg | 110.835 → 95.783 | 88.647 → 81.722 | 8.080 → 8.000 | 7.938 → 7.965 | 5.451 → 5.465 | 25.859 → 27.016 |
| bike.svg | 23.690 → 18.699 | 17.192 → 12.774 | 2.050 → 2.046 | 1.987 → 1.986 | 1.975 → 1.992 | 18.297 → 18.703 |
| base64-image.svg | 60.911 → 15.744 | 7.148 → 3.457 | 7.820 → 6.962 | 6.586 → 6.575 | 4.243 → 4.236 | 54.547 → 51.172 |
| marker-mid-chart.svg | 6.695 → 6.835 | 1.497 → 1.586 | 0.732 → 0.759 | 0.730 → 0.728 | 0.396 → 0.391 | 15.984 → 16.219 |
| filter-feDropShadow.svg | 11.987 → 12.338 | 0.491 → 0.501 | 6.689 → 6.977 | 6.797 → 7.152 | 2.145 → 2.180 | 20.297 → 21.078 |
| font-weight.svg | 177.967 → 68.139 | 167.580 → 58.245 | 1.669 → 1.629 | 1.622 → 1.576 | 2.611 → 2.619 | 22.969 → 20.547 |
| badges/coverage.svg | 9.122 → 9.379 | 0.628 → 0.708 | 0.464 → 0.447 | 0.447 → 0.431 | 0.646 → 0.638 | 16.734 → 17.031 |
| diagrams/graphviz.svg | 11.230 → 11.339 | 2.700 → 2.699 | 0.819 → 0.823 | 0.768 → 0.773 | 0.844 → 0.837 | 17.328 → 17.391 |
| publication/chart.svg | 14.839 → 15.552 | 2.225 → 2.409 | 4.239 → 4.318 | 4.254 → 4.237 | 1.178 → 1.179 | 19.266 → 19.750 |
| text/international.svg | 19.193 → 23.035 | 1.589 → 3.935 | 1.405 → 1.834 | 1.374 → 1.617 | 1.900 → 3.080 | 24.484 → 29.141 |
| visual/filters.svg | 19.840 → 20.205 | 0.596 → 0.624 | 14.422 → 14.967 | 14.383 → 14.940 | 6.628 → 3.712 | 23.844 → 23.469 |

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
  Warm parse took 3.46 ms on the valid sample, up from 2.39 ms in that
  earlier fork run. Upstream took 7.15 ms on this run. Export was within
  0.01 ms of the paired upstream measurement with the same 25,199-byte
  PDF. A temporary read can still increase the peak working set for
  large frames.
- **International text.** Upstream lost three color glyphs and clipped
  parts of the right-to-left labels. The fork passes all eight
  [region checks](../Corpus/regions.json) on this input. Its PDF grew from
  24,092 to 67,801 bytes. Color and alpha streams for the three extra
  glyphs account for 42,237 of those 43,709 additional bytes. On this
  sample the first draw took 3.84 ms longer and the median peak grew by
  4.66 MiB. The 95th percentile for subsequent parses (rank 43 of 45)
  rose from 2.02 to 4.31 ms.
- **Embedded font.** First parse and draw fell by about 110 ms. Most
  of the change is in parsing. The median subsequent draw and the size
  of the 34,478-byte PDF were effectively unchanged. The 95th percentile
  for subsequent parses fell from 181.80 to 59.81 ms.

The [font controls](../Corpus/RESULTS.md#revision-c156ca7) compare the
shapes of labels with alternate spellings of a family name. A color or
coverage test alone missed seven font substitutions in the previous run.

These results exercise the public API common to the two revisions.
The checked parser and bounded PDF exporter have additional work.
Applications should measure their own cache, layout, onscreen display
and main-thread time. See [the visual report](../Corpus/RESULTS.md)
for omissions and disagreements with both reference engines.
