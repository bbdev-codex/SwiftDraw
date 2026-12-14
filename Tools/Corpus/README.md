# SVG corpus for visual review

The [fixtures](Fixtures) are inputs for the developer-only
[swiftdraw-diff](../swiftdraw-diff) package. Rendering needs a logged-in macOS
session. The committed SVGs work offline once the tools have been built. No
browser libraries, network access or fixture downloads are needed by SwiftDraw.

From the repository root, with resvg installed, compare the same inputs on both
revisions. Pick a new output directory for each run. The renderer replaces its
entire output directory.

```sh
swift build --package-path Tools/swiftdraw-diff -c release -j 2
diff_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-diff
"$diff_tool" compare --base 0.31.0 --resvg --scale 2 --jobs 2 --out .build/corpus-2x Tools/Corpus/Fixtures
```

Keep the PNGs alongside `compare.json` for investigation. Inspect each reference
in context. For example, the Mermaid graphs must contain **Read**, **Valid?**,
**Store**, **Retry**, **input**, **Yes** and **No**. Two engines dropping every
XHTML label can give identical pixels. The draw.io diagram needs two pale blue
boxes, an arrow and two lines of text in each box. The Graphviz diagram uses
ordinary SVG text, where system font metrics and anchor handling can differ.

## Fixture provenance

* [generate-diagrams.py](generate-diagrams.py) contains the original source
  graphs and SHA-256 pins for each exporter. The three versions of
  [Mermaid](https://github.com/mermaid-js/mermaid) render one graph using HTML
  labels. [draw.io 32.8.3](https://github.com/jgraph/drawio/tree/v32.8.3)
  exports the gateway diagram through its browser API. [Viz.js](https://viz-js.com/)
  3.32.0 runs Graphviz 16.1.3 on the scheduler DOT graph.
  [Excalidraw](https://github.com/excalidraw/excalidraw) 0.17.6 draws the
  seeded sketch. These are original drawings. The generator normalizes line
  endings, removes trailing whitespace and unused network font declarations
  in the sketch and assigns a deterministic draw.io selector. See the
  [Mermaid](Notices/Mermaid-MIT.txt) and [Excalidraw](Notices/Excalidraw-MIT.txt)
  notices. The exporters themselves are not bundled.
* [Shields](https://github.com/badges/shields) generated four README badges
  using its static API, distributed here under the [MIT license](Notices/Shields-MIT.txt).
  The original requests were [flat](https://img.shields.io/badge/docs-stable-1769aa),
  [flat-square](https://img.shields.io/badge/coverage-98%25-26823D?style=flat-square),
  [plastic](https://img.shields.io/badge/test-verified-blue?style=plastic)
  and [for-the-badge](https://img.shields.io/badge/platform-iOS-6343a8?style=for-the-badge).
  The repository preserves the resulting bytes in case the service changes.
* [The clock icon](Fixtures/icons/figma-clock.svg) is an unchanged Figma export
  by [Bitcoin Design contributors](https://github.com/BitcoinDesign/Bitcoin-Icons/tree/bd5a9b0334073d4bb8899effeb06bcc400127700)
  from [svg/outline/clock.svg](https://github.com/BitcoinDesign/Bitcoin-Icons/blob/bd5a9b0334073d4bb8899effeb06bcc400127700/svg/outline/clock.svg),
  under its [MIT license](Notices/Bitcoin-Icons-MIT.txt).

Regenerating diagrams is optional and requires a network connection, Python 3,
curl and Chrome. Run `python3 Tools/Corpus/generate-diagrams.py`. Set `CHROME`
to an alternate executable if needed. Downloads are checked before execution
in a fresh headless profile with page network access blocked. The committed
exports use Chrome 159 on macOS. Browser and font versions affect geometry,
so inspect any regenerated files before committing them.

## Checking labels and other small features

After rendering, run the separate region checks even if the comparison found
regressions. Repeat with `--scale 1` and `--scale 3` in separate output folders
to catch rounding and sampling differences.

```sh
"$diff_tool" check Tools/Corpus/regions.json .build/corpus-2x
```

`check` reads the report PNGs without starting any renderer or changing the
existing scores. `checks.json` records the expected regions, observed coverage
and pass/fail state for every image, including the base revision and reference
engines when present. Exit 0 means all candidate checks passed. Exit 1 indicates
a candidate failure, including missing images and incorrect dimensions. Exit 2
indicates an invalid manifest, incompatible report or other tool error.

[regions.json](regions.json) maps relative image names without `.svg` to
the expected size in points and an array of checks. Each rectangle is
`[x, y, width, height]` in points, measured from the top left. At the report's
pixel scale, the percentage of pixels within `tolerance` of the specified
`#RRGGBB` color in **each** sRGB channel must fall inside the inclusive
`coverage` range. Images are composited onto white, exactly as for the pixel
diff. A one-pixel shortfall from resvg fitting fractional dimensions is padded
with white. Candidate dimensions must match exactly. To bound decoding the
tool accepts images up to 4096 pixels per side.

Use narrow regions isolated from other marks. The edge-label checks avoid
the line through the middle, and the arrowhead checks sample the wing beyond
the shaft. Coverage upper bounds reject blank backgrounds incorrectly filled
with the expected text color. These are visibility and position checks.
They cannot tell if labels are spelled correctly or whether type shaping and
kerning are exact. Review the images when a renderer disagrees.

## Additional offline inputs

[Reader.md](Reader.md) is a short original Markdown document that links to
the same images using ordinary, reference-style and HTML image syntax.
The art in `publication`, `text` and `visual` is original to this corpus and
covered by the repository license. Two SVGs embed resources from SwiftDraw
0.31.0 with the following provenance.

* [embedded-font.svg](Fixtures/text/embedded-font.svg) embeds the unchanged
  [Silkscreen WOFF2 fixture](../../SwiftDraw/Tests/Test.bundle/Silkscreen-Regular.woff2)
  under the [SIL Open Font License](Notices/Silkscreen-OFL.txt) from
  [the Silkscreen project](https://github.com/google/fonts/blob/main/ofl/silkscreen/OFL.txt).
  The mint row should use a pixel face and extend farther right than the white row.
* [raster.svg](Fixtures/visual/raster.svg) reuses the 16×16 pixel PNG in
  [LayerTree.FilterImageTests.swift](../../SwiftDraw/Tests/LayerTree/LayerTree.FilterImageTests.swift).
  The first copy stays square, the other stretches to twice its width.

The shape tests include transformed clip paths, group versus fill opacity,
pattern fills, a multi-stage filter, luminance masking, fragment references,
CSS inheritance and nested [viewports](https://www.w3.org/TR/SVG2/coords.html#PreserveAspectRatioAttribute).
Check the two right-aligned labels, each emoji, each side of the anchor guide,
the exponent and both limits of the integral separately. The draw.io heading
checks use the extra ink in bold text to distinguish it from the plain SVG
fallback. A missing filter shadow can easily be overlooked when inspecting a
transparent PNG against a dark background, so the Mermaid 12 shadow has its
own region too.
