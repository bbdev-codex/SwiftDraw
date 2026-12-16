# Reading the nested rendering results

These tables accompany the [fde96e2 study](../../RESULTS.md#revision-fde96e2).
The PNGs are unmodified 2× CLI captures. The authors drew
[embedded-viewports.svg](../../../../Samples.bundle/embedded-viewports.svg)
and [text-pattern-tiles.svg](../../../../Samples.bundle/text-pattern-tiles.svg)
for this fork under the [project license](../../../../LICENSE.txt).

- [corpus.tsv](corpus.tsv) counts input files at each scale and viewport.
  `cli` and `pages` count successful CLI images and native PDF pairs.
  `ref` counts reference images. `bytes` sums PDF file sizes.
  `missing` counts missing-content reports. `below` counts direct and PDF
  pairs below 1% on both backgrounds. `blank` counts pairs with no visible
  ink on either path. `score`, `resvg` and `either` count CLI matches with
  WebKit, resvg and either renderer. A dash indicates no region checks.
  The separately fitted field page has no additional CLI measurement.
- [pdf.tsv](pdf.tsv) gives the percentages on each background for every
  direct and PDF pair reaching 1% on at least one background.
- [samples.tsv](samples.tsv) contains four runs of the same 288 samples at
  2×. `base` identifies the comparison executable. `threshold` is the channel
  cutoff on a 0–255 scale. `WK` and `resvg` columns give percentages.
  `changed_pixels` compares the two SwiftDraw images. The SHA-256 is
  of the candidate PNG. A dash marks unavailable fields in the four
  rows for the malformed drawing. `category` measures change from the baseline.
  `verdict` describes the candidate alone. The
  [comparator](../../../swiftdraw-diff/Sources/swiftdraw-diff/Compare.swift)
  uses resvg for change detection on text samples. Check flagged images
  against literal controls before interpreting the scores.
- [regions.tsv](regions.tsv) groups the local sample checks. The documented
  set of 715 combines with 38 routing and 10 spacing checks. Eight extra
  harbor checks use the CLI viewport.

For reproduction, see the [corpus guide](../../README.md) and
[comparison at two thresholds](../Thresholds.md). Keep the source
inputs and scale fixed and report unavailable images alongside matches.
