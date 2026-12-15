# How the comparison changes with sensitivity

The [paired table](thresholds-aa55743.tsv) covers SwiftDraw [0.31.0](https://github.com/swhitty/SwiftDraw/tree/0.31.0)
and [aa55743](https://github.com/bbdev-codex/SwiftDraw/tree/aa5574311694b209c2ea4da32e3c7d957efa6c4c).
We used WebKit 22625.2.8.11.9 and resvg 0.51.0 on macOS 27.2.1 at 2× with
font smoothing off. Each of the four renderers produced 258 PNGs. Both
comparisons rejected the intentionally malformed `invalid.svg`. The two
runs used byte-identical SVGs and PNGs, including the nested key samples.

| Channel threshold | Unchanged | Improved | Within tolerance | Mixed | Flagged | Below 1% against either reference, upstream → fork |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 32 (default) | 188 | 38 | 10 | 12 | 11 | 204 → 240 of 258 |
| 8 | 188 | 41 | 9 | 12 | 9 | 178 → 204 of 258 |

The unchanged count includes the rejected input. The last column counts
rendered drawings only, using the better of the two comparisons even for
text. For its own verdict the tool uses only resvg on samples with text.
The regression tolerance is 0.5 percentage points at both thresholds.
Both comparison commands exit 1 for the flags.

In the table, `base` and `head` are the upstream and fork percentage
differences from WebKit. The corresponding `Resvg` columns compare against
resvg. `webkitResvg` measures disagreement between references. Each
score column ends in its channel threshold. `pixelsChanged` measures
the change between SwiftDraw versions independently of that threshold.

## Reviewing the changes

* Both [pixel grids](../RESULTS.md#revision-b39a85e) agree with WebKit.
  At the default threshold, small seams in the old rendering fall below
  the cutoff and the remaining disagreement with resvg looks worse.
  With greater sensitivity both become improvements. The other three
  category changes are `dash-declarations`, `textpath-circle` and
  `text-decoration`. See [dash checks](../RESULTS.md#revision-208f0d4).
* The two bidirectional samples, writing direction and color glyphs move
  closer to WebKit and farther from resvg at the default threshold.
  Check the [reading order and glyphs](../../../Documentation/SVGText.md#reference-differences-worth-checking).
  In [foreign-object-flex](../../../Samples.bundle/foreign-object-flex.svg),
  SwiftDraw and WebKit display the two-line [HTML labels](../../../Documentation/ForeignObject.md).
  The upstream version and resvg display the single-line SVG fallbacks.
* In `text-closed-path` both references omit some lettering.
  In `textpath-length` both ignore an explicit fitted length. See
  [the text measurements](../../../Documentation/SVGText.md#reference-differences-worth-checking)
  and [individual regions](../sample-regions.json).
* The [root filter](../RESULTS.md#revision-a62413b) and
  [negative gradient radius](../RESULTS.md#gradient-templates-and-invalid-radii)
  still need separate interpretation. The two references and the fork
  make different choices on these inputs.

No existing sample changed category, verdict or rendering status from
`9a946cb` to `aa55743` at either threshold. The additional
[opacity control](../RESULTS.md#revision-aa55743) scored zero against both
references at 2×. Its PDF seam defect was visible only at 1× and 3×.
Always include the alpha and region checks.

## Reproduce the paired table

Use the same checkout of the fork and the same [comparison tool](../../swiftdraw-diff)
for both runs. In the repository root, with resvg on the path, run

```sh
swift build -c release --package-path Tools/swiftdraw-diff -j 1
out=$(mktemp -d)
for n in 32 8
do
  rc=0
  Tools/swiftdraw-diff/.build/release/swiftdraw-diff compare \
    --base 0.31.0 --head HEAD --jobs 1 --resvg --scale 2 \
    --channel-threshold "$n" --out "$out/$n" Samples.bundle || rc=$?
  test "$rc" -le 1 && test -s "$out/$n/compare.json" || exit 1
done
python3 -B Tools/Corpus/Review/compare-thresholds.py "$out/32" "$out/8" > "$out/comparison.tsv"
```

The [pairing script](compare-thresholds.py) verifies the run settings,
sample inventory, rendering status, outputs and changed-pixel counts
before emitting the table. If the output bytes change between runs,
investigate that difference before attributing a score change to sensitivity.
