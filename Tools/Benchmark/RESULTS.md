# SwiftDraw performance on macOS

We measured upstream [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [2bb053e](https://github.com/bbdev-codex/SwiftDraw/tree/2bb053eff09edb2e7f9b2902dcf3a4036652dc23)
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
[raw samples](measurements-2bb053e.json) to repeat the comparison. The
[fd17514 run](measurements-fd17514.json) predates the corrections to spacing
around paths and directional marks. The [c94a862 run](measurements-c94a862.json)
predates the changes to text layout and accessibility. The
[c156ca7 run](measurements-c156ca7.json) predates the mask, blend,
filter and nested viewport changes.
The [earlier measurements](measurements-15967f1.json)
predate the changes to family matching and work limits.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 4.290 → 4.585 | 0.182 → 0.199 | 0.518 → 0.553 | 0.519 → 0.542 | 0.147 → 0.158 | 15.109 → 15.562 |
| p5.js.svg | 99.928 → 93.973 | 87.400 → 80.561 | 8.105 → 7.997 | 7.930 → 7.931 | 5.468 → 5.419 | 24.766 → 25.828 |
| bike.svg | 23.713 → 18.679 | 17.287 → 12.730 | 2.041 → 2.040 | 1.995 → 1.989 | 1.997 → 1.987 | 18.234 → 18.469 |
| base64-image.svg | 60.058 → 15.878 | 7.031 → 2.895 | 7.750 → 6.808 | 6.533 → 6.480 | 4.093 → 4.134 | 54.453 → 51.094 |
| marker-mid-chart.svg | 6.241 → 7.018 | 1.448 → 1.528 | 0.730 → 0.729 | 0.695 → 0.702 | 0.393 → 0.380 | 15.734 → 16.000 |
| filter-feDropShadow.svg | 11.103 → 11.982 | 0.472 → 0.487 | 6.434 → 7.328 | 6.665 → 6.687 | 2.197 → 2.147 | 20.000 → 19.750 |
| font-weight.svg | 178.336 → 69.388 | 168.000 → 58.287 | 1.704 → 1.663 | 1.644 → 1.607 | 2.607 → 2.637 | 22.547 → 20.641 |
| badges/coverage.svg | 9.607 → 9.745 | 0.642 → 0.695 | 0.480 → 0.455 | 0.463 → 0.428 | 0.655 → 0.651 | 16.734 → 17.031 |
| diagrams/graphviz.svg | 11.217 → 10.909 | 2.676 → 2.694 | 0.814 → 0.810 | 0.776 → 0.770 | 0.848 → 0.834 | 17.312 → 17.500 |
| publication/chart.svg | 15.177 → 15.649 | 2.293 → 2.430 | 4.296 → 4.297 | 4.222 → 4.240 | 1.194 → 1.183 | 19.312 → 19.844 |
| text/international.svg | 16.803 → 23.465 | 1.505 → 3.958 | 1.360 → 1.857 | 1.340 → 1.611 | 1.861 → 3.060 | 24.516 → 29.344 |
| visual/filters.svg | 19.776 → 20.323 | 0.583 → 0.615 | 14.472 → 15.023 | 14.407 → 15.016 | 6.614 → 3.843 | 22.453 → 24.031 |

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
  Warm parse took 2.89 ms on the valid sample, up from 2.39 ms in that
  earlier fork run. Upstream took 7.03 ms. Export took 4.13 ms compared with
  4.09 ms upstream, with an identical size of 25,199 bytes. A temporary
  read can still increase the peak working set for large frames.
- **International text.** Upstream lost three color glyphs and clipped
  parts of the right-to-left labels. The fork passes all eight
  [region checks](../Corpus/regions.json) on this input. Its PDF grew from
  24,092 to 67,801 bytes. Color and alpha streams for the three extra
  glyphs account for 42,237 of those 43,709 additional bytes. On this
  sample first parse and draw took 6.66 ms longer and the median peak
  grew by 4.83 MiB. The 95th percentile for subsequent parses (rank 43
  of 45) rose from 1.92 to 4.47 ms.
- **Embedded font.** First parse and draw fell by about 110 ms. Most
  of the change is in parsing. The median subsequent draw and the size
  of the 34,478-byte PDF were effectively unchanged. The 95th percentile
  for subsequent parses fell from 172.33 to 62.24 ms.

The [font controls](../Corpus/RESULTS.md#revision-c156ca7) compare the
shapes of labels with alternate spellings of a family name. A color or
coverage test alone missed seven font substitutions in the previous run.

## Checking the spacing change

A [separate paired run](measurements-fd17514-to-2bb053e.json) compares
the previous fork revision `fd17514` with `2bb053e`. It uses the same
12 inputs, five launches per side and 16 iterations per launch. The
median time to first parse and draw changed by at most 0.42 ms in
either direction. On the international sample, the medians were
23.32 and 23.19 ms, with peak memory at 29.16 and 29.08 MiB. The
additional cost relative to upstream was already present before
the spacing fix. All 12 PDF sizes were unchanged between these two
fork revisions.

These results exercise the public API common to the two revisions.
The checked parser and bounded PDF exporter have additional work.
Applications should measure their own cache, layout, onscreen display
and main-thread time. See [the visual report](../Corpus/RESULTS.md)
for omissions and disagreements with both reference engines.
