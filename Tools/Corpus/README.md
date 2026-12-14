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
