# SwiftDraw performance on macOS

We measured upstream [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [c156ca7](https://github.com/bbdev-codex/SwiftDraw/tree/c156ca7e852f3f8a9d47ac5209b59709b6c658d4)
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
[raw samples](measurements-c156ca7.json) to repeat the comparison. The
[earlier measurements](measurements-15967f1.json) predate the changes
to family matching and work limits.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 4.427 → 4.993 | 0.180 → 0.213 | 0.562 → 0.588 | 0.545 → 0.577 | 0.151 → 0.168 | 15.062 → 15.391 |
| p5.js.svg | 98.167 → 90.293 | 85.348 → 78.773 | 7.912 → 8.090 | 7.827 → 7.786 | 5.377 → 5.342 | 24.578 → 25.312 |
| bike.svg | 23.369 → 18.302 | 16.962 → 12.530 | 2.045 → 2.021 | 2.020 → 1.985 | 1.988 → 1.956 | 18.344 → 18.562 |
| base64-image.svg | 56.903 → 15.438 | 6.959 → 2.920 | 7.808 → 6.914 | 6.534 → 6.583 | 4.102 → 4.156 | 54.844 → 51.188 |
| marker-mid-chart.svg | 6.482 → 6.517 | 1.456 → 1.553 | 0.751 → 0.762 | 0.734 → 0.725 | 0.397 → 0.397 | 15.750 → 16.016 |
| filter-feDropShadow.svg | 11.777 → 12.006 | 0.493 → 0.546 | 6.755 → 7.249 | 6.679 → 6.937 | 2.219 → 2.256 | 19.781 → 20.594 |
| font-weight.svg | 179.063 → 69.339 | 167.394 → 58.533 | 1.655 → 1.664 | 1.602 → 1.622 | 2.624 → 2.662 | 22.500 → 20.609 |
| badges/coverage.svg | 9.327 → 8.924 | 0.612 → 0.677 | 0.463 → 0.459 | 0.447 → 0.445 | 0.629 → 0.628 | 16.828 → 17.031 |
| diagrams/graphviz.svg | 11.408 → 10.907 | 2.615 → 2.618 | 0.804 → 0.807 | 0.752 → 0.757 | 0.822 → 0.821 | 17.297 → 17.391 |
| publication/chart.svg | 14.456 → 14.903 | 2.169 → 2.293 | 4.189 → 4.233 | 4.154 → 4.151 | 1.149 → 1.153 | 19.281 → 19.703 |
| text/international.svg | 15.851 → 22.271 | 1.488 → 3.903 | 1.367 → 1.800 | 1.353 → 1.607 | 1.850 → 3.020 | 24.484 → 29.078 |
| visual/filters.svg | 19.004 → 20.022 | 0.567 → 0.588 | 14.158 → 14.742 | 14.146 → 14.541 | 6.490 → 3.815 | 21.969 → 23.719 |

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
  On the valid sample warm parse costs about 0.53 ms more than in that
  earlier fork run. Export is back within 0.06 ms of the paired upstream
  measurement, with the same 25,199-byte PDF. A temporary read can still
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
