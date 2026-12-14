# Cache cost and long labels

On Apple platforms, `svg.retainedByteCost` estimates the bytes retained by a parsed document. Use it as a weight in a client cache. It walks the draw commands, so measure once at insertion. The estimate includes the command arrays' capacity, title and description text, dash arrays, Core Graphics paths, image buffers and common filter data. Nested masks, patterns and filter image commands are traversed iteratively. Shared buffers and retained graphics objects are identified by storage identity. Two independently allocated paths with equal geometry both occupy memory.

For indexed and opaque images, the estimate reserves at least four bytes per pixel or the actual row stride, whichever is greater. It also charges the compressed bitmap data of a retained filter image layer. Framework objects and allocation overhead can only be estimated. For example, Core Graphics exposes no array of gradient stops, so the estimate allows two RGBA stops. Separate documents can share some underlying storage.

Exclude the source XML, caller's destination, output image or PDF, temporary filter and mask surfaces, decoder scratch buffers and system font caches from this estimate. Budget those separately with the [resource limits](ResourceLimits.md). The built-in file cache adds the source snapshot and URL length when admitting a document. It skips individual entries larger than the configured limit and removes stale replacements. NSCache manages aggregate retention and can purge entries under memory pressure. Its total cost limit is advisory. A zero limit keeps NSCache's unlimited-cost behavior.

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
