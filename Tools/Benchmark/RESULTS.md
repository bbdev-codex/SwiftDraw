# SwiftDraw performance on macOS

## Revision fde96e2

The published [Apple runtime](https://github.com/bbdev-codex/SwiftDraw/tree/fde96e299ac31d9fb15414b4755aed52b3dfafd1)
parsed the embedded font and image more quickly than upstream. It spent
more time on international text. Check these numbers alongside the
[bitmap, PDF and label comparisons](../Corpus/RESULTS.md#revision-fde96e2).
An omitted glyph can make a renderer look fast.

### Method

These are separate client runs on an Apple M2 with 24 GiB of memory,
macOS 27.2.1, Xcode 27.2 and Swift 6.4.2. We built the same optimized
[public client](main.swift) against each checkout. All twelve offline
inputs, the client source and the Git revisions are identified in the
raw JSON. Use [the benchmark commands](README.md) with
`--launches 4 --repeats 16`. The driver reverses the order of the two
clients on alternate pairs, giving two pairs in each order per input.
The launches ran serially with simulators shut down and builds paused.
Before each comparison, the ten most recent one-second samples had to
average over 75% CPU idle, with each at least 55% idle and one-minute
load below 12. Mean idle was 76.2% for the upstream comparison and
75.6% for the previous pin at launch. Two-second samples during those
runs averaged 67.25% and 63.79% idle respectively, including the
benchmark itself. System services continued running.

Values show baseline → `fde96e2`. The first timing is the median of
four first parses plus first draws, in milliseconds. It excludes
launch and file reading. Warm timings pool the next 15 iterations per
process, 60 observations per cell. Each iteration reparses the input,
draws the same document into two fresh bitmaps and exports a PDF at
its authored size. Both bitmaps have a 1,024-pixel long edge.
Peak MiB is the median process high-water mark across four launches.
Small changes can reflect scheduling, font caches and system activity.

### Compared with 0.31.0

[Raw launch data](measurements-fde96e2.json) compare
[`9bbffd2`](https://github.com/swhitty/SwiftDraw/tree/9bbffd243ebefb45c943468150375564e4e203a5)
with the published runtime.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 4.020 → 4.142 | 0.162 → 0.149 | 0.543 → 0.525 | 0.541 → 0.520 | 0.156 → 0.136 | 15.273 → 15.891 |
| p5.js.svg | 99.806 → 93.927 | 84.106 → 78.460 | 9.261 → 9.411 | 9.165 → 9.317 | 6.077 → 6.107 | 24.656 → 26.273 |
| bike.svg | 20.926 → 16.952 | 14.734 → 10.793 | 2.169 → 2.218 | 2.117 → 2.176 | 2.065 → 2.155 | 18.281 → 18.969 |
| base64-image.svg | 63.529 → 17.300 | 6.864 → 3.767 | 9.242 → 8.057 | 7.786 → 7.666 | 4.962 → 4.814 | 54.430 → 51.445 |
| marker-mid-chart.svg | 6.351 → 6.634 | 1.425 → 1.550 | 0.849 → 0.851 | 0.827 → 0.838 | 0.445 → 0.449 | 15.828 → 16.469 |
| filter-feDropShadow.svg | 12.053 → 12.267 | 0.393 → 0.406 | 7.172 → 7.985 | 7.213 → 7.971 | 2.288 → 2.513 | 19.367 → 20.211 |
| font-weight.svg | 204.652 → 68.585 | 193.343 → 58.021 | 1.988 → 1.933 | 1.930 → 1.910 | 2.997 → 2.955 | 22.070 → 20.891 |
| badges/coverage.svg | 7.291 → 8.548 | 0.527 → 0.609 | 0.467 → 0.453 | 0.459 → 0.439 | 0.631 → 0.640 | 16.781 → 17.398 |
| diagrams/graphviz.svg | 9.124 → 9.173 | 2.171 → 2.259 | 0.798 → 0.806 | 0.768 → 0.767 | 0.815 → 0.819 | 17.406 → 17.977 |
| publication/chart.svg | 13.086 → 14.057 | 1.832 → 1.960 | 4.271 → 4.305 | 4.246 → 4.248 | 1.135 → 1.136 | 19.297 → 20.281 |
| text/international.svg | 16.396 → 22.540 | 1.396 → 4.427 | 1.458 → 1.893 | 1.450 → 1.692 | 1.941 → 3.063 | 24.430 → 28.281 |
| visual/filters.svg | 19.970 → 20.940 | 0.435 → 0.491 | 15.208 → 15.744 | 15.178 → 15.770 | 6.871 → 3.874 | 22.031 → 22.805 |

On the embedded font, the median first parse and draw fell from
204.65 to 68.59 ms. The 95th percentile of the warm parses fell
from 202.27 to 62.96 ms, using rank 57 of 60. The embedded image
also improved in both launch orders. The font and image PDFs kept
their previous sizes of 34,478 and 25,199 bytes.

International text took 6.14 ms more at first draw and 3.85 MiB more
at peak. The PDF grew from 24,092 to 65,778 bytes. The fork draws
color glyphs that upstream omitted. On the filter sheet, export fell
from 6.87 to 3.87 ms, while the first draw changed direction between
the two launch orders. These are measurements of the shared library
API. Checked loading, previews, interaction and application memory
need separate measurements.

### Compared with the previous application pin

The [second set of launches](measurements-fde96e2-previous.json)
compares [`987b005`](https://github.com/bbdev-codex/SwiftDraw/tree/987b005a813364f01a53518a9b32ccfa166a281a)
with `fde96e2`. Both already include the earlier font and image work.
The two runs used the same `fde96e2` executable. Its medians can vary
across runs. Compare the two columns within one run.

| SVG | First parse + draw | Parse | Draw | Redraw | PDF | Peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| chart.svg | 4.524 → 4.668 | 0.173 → 0.173 | 0.596 → 0.594 | 0.590 → 0.588 | 0.159 → 0.158 | 15.695 → 15.883 |
| p5.js.svg | 93.425 → 94.077 | 77.139 → 75.819 | 9.326 → 9.210 | 9.185 → 9.101 | 6.124 → 6.045 | 26.078 → 26.312 |
| bike.svg | 16.275 → 16.835 | 10.316 → 10.611 | 2.119 → 2.169 | 2.100 → 2.159 | 2.054 → 2.118 | 18.766 → 18.984 |
| base64-image.svg | 17.280 → 17.247 | 3.814 → 3.781 | 8.077 → 8.066 | 7.683 → 7.678 | 4.850 → 4.836 | 51.258 → 51.438 |
| marker-mid-chart.svg | 6.578 → 6.636 | 1.514 → 1.534 | 0.833 → 0.836 | 0.815 → 0.818 | 0.445 → 0.445 | 16.227 → 16.484 |
| filter-feDropShadow.svg | 13.099 → 13.203 | 0.432 → 0.423 | 8.225 → 8.244 | 8.177 → 8.202 | 2.633 → 2.631 | 19.914 → 20.109 |
| font-weight.svg | 68.424 → 63.229 | 55.030 → 58.041 | 1.830 → 1.922 | 1.805 → 1.901 | 2.810 → 2.958 | 20.547 → 20.867 |
| badges/coverage.svg | 9.195 → 9.163 | 0.711 → 0.716 | 0.525 → 0.543 | 0.509 → 0.519 | 0.740 → 0.751 | 17.023 → 17.398 |
| diagrams/graphviz.svg | 8.880 → 10.094 | 2.213 → 2.275 | 0.808 → 0.810 | 0.772 → 0.769 | 0.818 → 0.821 | 17.367 → 17.953 |
| publication/chart.svg | 14.098 → 13.356 | 2.228 → 2.238 | 4.714 → 4.926 | 4.524 → 4.941 | 1.269 → 1.317 | 19.750 → 20.289 |
| text/international.svg | 20.197 → 22.405 | 3.641 → 4.154 | 1.803 → 1.765 | 1.619 → 1.573 | 3.002 → 2.854 | 29.008 → 28.258 |
| visual/filters.svg | 19.311 → 19.012 | 0.442 → 0.436 | 14.650 → 14.645 | 14.624 → 14.619 | 3.569 → 3.546 | 22.531 → 22.781 |

Nine first-draw medians changed by less than 1 ms. For Graphviz
and international text, the first-draw difference changed sign
depending on which client ran first. With only two pairs per order,
the measurements cannot establish a consistent first-draw penalty
for these inputs. Warm parsing of international text took 0.51 ms
longer and its median peak fell by 0.75 MiB. The [corpus study](../Corpus/RESULTS.md#bitmap-and-pdf-replay)
checked all eight international text regions on the CLI, bitmap
and PDF paths at 1×, 2× and 3×. All passed.

The embedded font had a faster first draw but a slower median warm
parse. Its 95th percentile warm parse changed from 63.79 to 65.40 ms.
The only PDF byte count that changed in these twelve examples was
international text, from 67,801 to 65,778 bytes. Equal sizes do not
establish equal output.

## Earlier measurements

We measured upstream [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [2bb053e](https://github.com/bbdev-codex/SwiftDraw/tree/2bb053eff09edb2e7f9b2902dcf3a4036652dc23)
on the same Apple M2 with 24 GiB, macOS 27.2.1, Xcode 27.2 and Swift 6.4.2.
The largest reductions in time to first draw were on the embedded font
and PNG samples. International text required more work and memory.
Most small icons and diagrams had similar drawing times.

### How to read the measurements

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

### Explaining the changes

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

### Checking the spacing change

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
