# Four CSS drawings and their controls

[SwiftDraw 6f2e9c4](https://github.com/bbdev-codex/SwiftDraw/tree/6f2e9c49f2df138b1836ac928cfc777bc4d304bb)
passed **all 12 local checks** at 1×, 2× and 3×. At 2×, each chart
matched its fixed control byte for byte in the native PNG, direct draw
and PDF replay. The [paired data](comparison.tsv) include both renderers
used for reference and the measured coverage of each region.

Before the changes, three charts rendered as white rectangles. The fourth drawing contained
a small orange dot at the old coordinates. SwiftDraw and resvg agreed on
all four images, and the native drawing and PDF replay had zero measured
difference. **Eleven of twelve checks failed** in each of those paths.
The only passing check was for the absence of a print-only line.

The baseline is [SwiftDraw c3988e1](https://github.com/bbdev-codex/SwiftDraw/tree/c3988e1f672a71c3a69419b4359e7cacfb2b131c).
The images below are unmodified 2× PNGs. The control column uses the
same SwiftDraw CLI with fixed colors and coordinates. The last column
shows WebKit rendering the original CSS. The controls and probes are
original examples for this fork under the
[project license](../../../../LICENSE.txt).

| CSS input | Before | After | Fixed control | WebKit on CSS input |
| --- | --- | --- | --- | --- |
| [Geometry](before/probes/svg/css-geometry.svg) | ![A small dot near the origin](before/probes/swiftdraw/css-geometry.png) | ![Blue rectangle and orange point](after/probes/swiftdraw/css-geometry.png) | [![Blue node and orange point](before/controls/swiftdraw/css-geometry.png)](before/controls/svg/css-geometry.svg) | ![Blue node and orange point](before/probes/webkit/css-geometry.png) |
| [Parent scope](before/probes/svg/css-scope.svg) | ![No visible lines](before/probes/swiftdraw/css-scope.png) | ![Blue inherited line, orange override and green fallback](after/probes/swiftdraw/css-scope.png) | [![Blue, orange and green](before/controls/swiftdraw/css-scope.png)](before/controls/svg/css-scope.svg) | ![All three lines](before/probes/webkit/css-scope.png) |
| [Screen media](before/probes/svg/css-screen.svg) | ![No visible lines](before/probes/swiftdraw/css-screen.png) | ![Screen chart with two lines](after/probes/swiftdraw/css-screen.png) | [![Blue and orange with a clear lower band](before/controls/swiftdraw/css-screen.png)](before/controls/svg/css-screen.svg) | ![Two screen lines](before/probes/webkit/css-screen.png) |
| [Series colors](before/probes/svg/css-series.svg) | ![No visible lines](before/probes/swiftdraw/css-series.png) | ![Three intact series](after/probes/swiftdraw/css-series.png) | [![Blue, orange and green](before/controls/swiftdraw/css-series.png)](before/controls/svg/css-series.svg) | ![All three lines](before/probes/webkit/css-series.png) |

## Read the checks in order

Each input measures 120 × 48 CSS pixels. The [manifest](before/regions.json)
requires 98–100% coverage of each interior rectangle with a tolerance of
three per sRGB channel over white. The [saved results](before.tsv) show the
three percentages in manifest order, with one row per input and renderer.

| Input | First check | Second check | Third check | Before CLI vs WebKit | Before CLI vs resvg |
| --- | --- | --- | --- | ---: | ---: |
| Geometry | Blue rectangle sized by a rule | Orange circle moved and enlarged | No point at (6, 6) | 97.7171% | 0% |
| Parent scope | Inherited alias remains blue | Child override is orange | A cycle selects green fallback | 99.6223% | 0% |
| Screen media | Print sheet cannot erase blue | Screen block supplies orange | Print-only strip stays white | 99.6223% | 0% |
| Series colors | Case-sensitive root variable | Group override | RGB fallback with commas | 99.6223% | 0% |

The percentages at right measure the share of differing ink after blur,
with a channel threshold of 32. An opaque white canvas still passes the
PDF transparency test. Each WebKit probe PNG matches its control byte
for byte. For each of the eight inputs, the SwiftDraw CLI PNG matches
both [direct drawing](before/probes-pdf/direct/) and
[PDF playback](before/probes-pdf/pdf/) byte for byte.

| 2× region checks | SwiftDraw CLI | Direct | PDF playback | WebKit | resvg |
| --- | ---: | ---: | ---: | ---: | ---: |
| Before, CSS probes | 1/12 | 1/12 | 1/12 | 12/12 | 1/12 |
| Before, fixed controls | 12/12 | 12/12 | 12/12 | 12/12 | 12/12 |
| After, CSS probes | 12/12 | 12/12 | 12/12 | 12/12 | 1/12 |
| After, fixed controls | 12/12 | 12/12 | 12/12 | 12/12 | 12/12 |

The new native renders measured 0.0000% different from WebKit on each
2× probe. The resvg 0.51.0 score still favors the original almost empty
images. Compare the [Geometry page](after/probes-pdf/pages/css-geometry.pdf)
with its [fixed control](after/controls-pdf/pages/css-geometry.pdf).

The [combined sample checks](../../README.md#running-all-sample-checks-together)
also include ten computed-value checks and twelve checks for two gate
panels built with `switch`, `use` and XHTML. SwiftDraw, PDF replay and WebKit
passed 34/34 at every scale. resvg passed 15/34. For screen and print
selection see the [loading guide](../../../../Documentation/NativeRendering.md#choosing-styles-for-screen-and-print).

Captured on macOS 27.2.1 (26B131) with WebKit 22625.2.8.11.9, font
smoothing off, resvg 0.51.0 and filter downsampling 4. See the
[tool digests](before/capture.json), [184 library source digests](before/sources.sha256)
and [file inventory](before/SHA256SUMS). The [new tool digests](after/capture.json),
[187 source digests](after/sources.sha256) and [output hashes](after/SHA256SUMS)
identify the second capture. Both reference renderers produced identical
probe and control results across the two captures. The two WebKit driver
builds have different executable hashes.
The SVGs, PNGs, PDFs, PDF scores
and check reports retain their original bytes. The CLI scores retain the
executable basename and omit its absolute path.

## Check the archive offline

Run in this directory with Python 3.9 or later. The report reads the
existing scores, coverage and pass flags. It validates their identities,
dimensions and hashes. There is no pixel scorer in the Python code.
The original capture exits 1. Comparing it with the new capture exits 0.

```sh
(cd before && shasum -a 256 -c SHA256SUMS)
out=$(mktemp -d)
code=0
python3 compare-css.py before >"$out/before.tsv" || code=$?
test "$code" -eq 1
cmp before.tsv "$out/before.tsv"
(cd after && shasum -a 256 -c SHA256SUMS)
python3 compare-css.py before after >"$out/comparison.tsv"
cmp comparison.tsv "$out/comparison.tsv"
```

With a local [comparison tool](../../../swiftdraw-diff/), add
`--check-tool /path/to/swiftdraw-diff` to repeat all 120 measurements per capture.
It invokes only the existing `check` command on temporary copies. Neither
the archive nor the input scores change. The recorded SHA-256 digests are

```text
627571f2dd1393562fed990bb900a31201ad4a0394816aef504ff3812af0b7d7  before/SHA256SUMS
899d4ec7bf5a57265f4381c8f112c52d400682cbce596ab418c502ea5b5dbf94  before.tsv
83441a3b1d07d5a88240d5c99effcceb4120c1050c716cb19666fbe2cb91d0eb  after/SHA256SUMS
5c99b485dac9af4ffeaa797d9508f074165d0a25b87c9e73e8f642346af18b6f  comparison.tsv
```

## Pair a new capture

Use the same scale, OS, reference engines, smoothing, channel threshold
and inputs. From a clean SwiftDraw checkout, make a directory for the
release tools and record `source-before` there immediately before building.
Write `source-after` with the same command after building. Retain
`swiftdrawcli` and `swiftdraw-pdf-diff` in that directory. The packager
checks the recorded paths and bytes against the full revision in Git.

```sh
git ls-files -z -- Package.swift DOM/Sources SwiftDraw/Sources WOFF/Sources |
  xargs -0 shasum -a 256 >"$tools/source-before"
```

Use separate output roots for probes and controls. In the input directory,
copy `before/probes/svg` as `probes`, `before/controls/svg` as `expected` and
`before/regions.json` as `regions.json`. For each set, supply the following
records from the [corpus workflow](../../README.md#checking-labels-and-other-small-features).

* `hashes` contains SHA-256 lines in `shasum -a 256` format for the four
  executables named in `capture.json`, the region manifest and the four
  input SVGs. The loader compares basenames only and never executes a
  path found in a log.
* `2/` contains the report with `--resvg --scale 2 --jobs 1` and its
  `check` result. `2-pdf/` contains the native report with
  `--scale 2 --filter-downsampling 4 --regions`, including PDF pages.
  Preserve the reports on status 1. Investigate status 2 before archiving.

From this review directory, write a new archive and compare both captures.

```sh
python3 save-css.py after --repo "$checkout" --revision "$(git -C "$checkout" rev-parse HEAD)" \
  --tools "$tools" --inputs "$inputs" --probes "$probes" --controls "$controls"
python3 compare-css.py before after --check-tool "$diff_tool" >comparison.tsv
```

The second archive determines the exit status. Exit 0 requires successful
CLI, direct drawing and PDF checks for all probes and controls, together
with complete PDF evidence below the 1% threshold on both mattes.
Exit 1 identifies a native failure. Exit 2 identifies malformed evidence
or a change in inputs, expectations, settings or reference results.
Reference disagreements remain in the table. Capture and compare 1× or
3× separately with the matching `--scale` and output folders.
