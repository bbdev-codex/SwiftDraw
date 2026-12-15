# Cache cost and long labels

On Apple platforms, `svg.retainedByteCost` estimates the bytes retained by a parsed document. Use it as a weight in a client cache. It walks the draw commands, so measure once at insertion. The estimate includes the command arrays' capacity, title and description text, dash arrays, Core Graphics paths, image buffers and common filter data. Nested masks, patterns and filter image commands are traversed iteratively. Shared buffers and retained graphics objects are identified by storage identity. Two independently allocated paths with equal geometry both occupy memory.

For indexed and opaque images, the estimate reserves at least four bytes per pixel or the actual row stride, whichever is greater. It also charges the compressed bitmap data of a retained filter image layer. Each distinct native gradient contributes five `CGFloat` values per stop for RGBA and location. For varying alpha, the estimate also includes the retained source stops. Framework objects and allocation overhead can only be estimated. Separate documents can share some underlying storage.

The estimate excludes source XML, the caller's destination, output image or PDF, temporary filter and mask surfaces, decoder scratch buffers and system font caches. Budget those separately with the [resource limits](ResourceLimits.md).

## File cache

The failable file and bundle initializers use `SVGGCache.shared`. Its default cost limit is 2 MiB with WatchKit, 200 MiB with AppKit and 50 MiB on other supported platforms. Use `SVGGCache.shared.currentCost` to inspect the aggregate estimate and `SVGGCache.shared.removeAll()` to clear it. Drawings held by a caller remain usable. A separate `SVGGCache(totalCostLimit:)` accepts a custom limit in bytes. Zero permits unlimited cost and a negative limit disables admission.

The built-in file cache adds the source snapshot and URL length when admitting a document. It skips individual entries larger than the configured limit and removes stale replacements. It evicts least-recently-used values before admitting a new item. Reads and inserts share a short lock. File I/O, parsing and document cost estimation run outside it. Memory pressure clears the cache. The total cost limit caps the combined estimate. Process memory can be higher.

Each automatic hit compares the actual bytes, rendering options and default viewport. An explicit `svg(fileURL:)` lookup rechecks the bytes of an automatic entry and returns it only for default options with no viewport. A manual `setSVG(_:for:)` entry has no snapshot and is returned only by an explicit lookup. The throwing initializers bypass this cache so a hit never skips a caller's limits or diagnostics.

## Profiling long text

[The developer benchmark](../Tools/TextMetrics/bench.py) creates its SVGs locally and invokes the macOS CLI in fresh processes. It draws straight text and individually rotated glyphs into the same 140 by 80 pixel destination. Most glyphs extend past the viewport. This keeps the output area constant while stressing shaping, path construction and file-cache admission.

```sh
swift build -j 1 --product swiftdrawcli
python3 Tools/TextMetrics/bench.py .build/debug/swiftdrawcli > .build/long-text.json
```

For a comparison, run the same script with the earlier revision's CLI path and a separate JSON destination. Each measurement includes CLI startup, loading, SVG parsing, cache insertion and PNG export. Wall time comes from a monotonic clock around the process. Memory and user CPU come from macOS `/usr/bin/time -l`. All eight pairs had identical PNG hashes at the two revisions. The synthetic labels test scaling behavior. They do not predict UI latency or the memory footprint of a reader displaying a particular document.

The following medians use three runs per cell on macOS 27.2.1 arm64 with Swift 6.4.2 debug builds. The baseline was `1714bee` and the candidate was `fe0df3b`. Memory is in decimal MB. Resident size and the peak footprint reported by macOS measure different things.

| 8,192 letters | Wall ms | User CPU s | Max resident MB | Peak footprint MB |
|---|---:|---:|---:|---:|
| Straight before | 1,627 | 1.57 | 51.2 | 19.7 |
| Straight after | 78 | 0.06 | 31.6 | 11.9 |
| Rotated 15° before | 2,809 | 2.78 | 73.1 | 26.0 |
| Rotated 15° after | 557 | 0.53 | 58.3 | 32.6 |

Profiling attributed most straight-text time to Core Graphics appending a transformed path to a growing destination. The writer now transforms each incoming outline first. Rotated glyphs produced many independently allocated paths. Comparing those by geometry during cache admission caused quadratic work. The storage-based estimate avoids that comparison. The rotated case still generates separate commands per letter, and its peak footprint increased in this run. The benchmark reports both memory counters to make this tradeoff visible.

## Alternating writing directions and glyph orientations

A column alternating Latin and CJK glyphs needs a change of orientation at every character. Upright cursive letters need isolated forms. Both can trigger one Core Text line per character. Each shaping operation charges the work budget for line setup. Within one SVG text element, SwiftDraw reuses up to 64 isolated single-scalar shapes for the current style. It also reuses up to 16 fallback font writers and their color images while projecting a run. Multiple-scalar clusters keep their individual shaping.

To profile the two cases with the same command-line setup, run the extended script against the CLI from each revision.

```sh
python3 Tools/TextMetrics/bench.py --suite vertical .build/debug/swiftdrawcli > .build/vertical-bench.json
```

These debug medians compare `2bb03d1` and `0f5badd` on the same Mac as above. All eight pairs had identical PNG hashes. The benchmark ran serially on a shared machine, so other activity affects wall time. User CPU time also fell substantially.

| 8,192 characters | Wall ms | User CPU s | Max resident MB | Peak footprint MB |
|---|---:|---:|---:|---:|
| Alternating Latin and CJK before | 3,930 | 2.99 | 120.2 | 59.7 |
| Alternating Latin and CJK after | 789 | 0.76 | 101.4 | 48.3 |
| Isolated Arabic before | 3,659 | 2.99 | 84.6 | 30.6 |
| Isolated Arabic after | 486 | 0.47 | 77.2 | 27.1 |

## Text under a filter

A filtered group needs its label's bounds when establishing the filter region. SwiftDraw now measures the same character cells it draws. This removes a second pass through shaping and a second charge against the document's work budget. The [layout test](../SwiftDraw/Tests/LayerTree/LayerTree.TextBoundingBoxTests.swift) uses a budget that permits one layout and checks that the bounds include a shifted baseline.

The filtered suite compares a plain group with a group translated by `feOffset`. A fixed 140 by 80 filter region keeps surface area independent of the label length. Run the command with the debug CLI from each revision.

```sh
python3 Tools/TextMetrics/bench.py --suite filtered .build/debug/swiftdrawcli > .build/filtered-bench.json
```

These three-run medians use macOS 27.2.1 arm64 and Swift 6.4.2. The baseline executable was built at `f5575da`, which has the same renderer as `024aff1`. The candidate was `cc35206`. All eight pairs of PNG hashes matched across the four lengths and two modes.

| 8,192 letters | Wall ms | User CPU s | Max resident MB | Peak footprint MB |
|---|---:|---:|---:|---:|
| Plain before | 84.30 | 0.07 | 37.7 | 16.0 |
| Plain after | 92.25 | 0.07 | 40.2 | 19.1 |
| Filtered before | 135.14 | 0.12 | 41.3 | 18.7 |
| Filtered after | 92.10 | 0.07 | 39.0 | 17.1 |

In a second run with seven trials at 8,192 letters, the order of the two executables alternated between trials. The filtered median fell from 141.42 to 95.71 ms. The plain median rose from 90.96 to 94.27 ms, with the same 0.07 seconds of reported user CPU. The plain label's peak footprint was 17.9 MB before and 17.7 MB after in that run. The benefit was clearest on long filtered labels. The 128-letter filtered case in the first run took 22.67 ms before and 23.65 ms after.
