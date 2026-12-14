# SVG text in Apple-platform renderers

SwiftDraw shapes SVG labels with Core Text. Outline commands preserve vector text in scalable images and PDF output. Bitmap color glyphs such as emoji use bounded image layers. Installed fonts, embedded fonts and the platform's fallback fonts affect the result. See [native diagram labels](ForeignObject.md) for the separate XHTML subset.

## Text content and positioning

- An `a` inside a text run contributes styled spans. Links never execute. A local `tref` includes descendant character data from the referenced element and uses the caller's style, following [SVG 1.1 text references](https://www.w3.org/TR/SVG11/text.html#TRefElement). The parser counts reference expansion and ignores external targets.
- Character positioning and `textLength` adjustment are shared by straight and curved runs. Core Text positions include vertical offsets for accents and vowel signs. Descendant coordinate lists take precedence over the enclosing lists. A fitted span or an absolute position inside the range can prevent a second fit by an ancestor.
- A `textPath` can use inline path data or refer to local SVG geometry. Absolute start offsets use [the geometry's pathLength calibration](https://www.w3.org/TR/SVG2/paths.html#PathLengthAttribute). Percentages always use the measured path. Multiple paths and intervening straight runs retain source order.
- Solid underlines, overlines and line-through strokes accept SVG presentation attributes, stylesheets and inline CSS. Each line keeps the declaring text element's paint, font and paint order. A child that declares a new underline replaces only that line. Geometry follows the glyph cells on a curve. See [SVG 2 text decoration](https://www.w3.org/TR/SVG2/text.html#TextDecoration). Dashed, dotted, wavy and double decorations and explicit decoration thickness are outside this subset.
- Text arithmetic can exceed the coordinate range even with syntactically valid input. The renderer reports a missing-content diagnostic and omits the unusable label. Valid siblings still render. [Resource limits](ResourceLimits.md) also bound text shaping and outline expansion.

## Reference differences worth checking

1. In `text/textPath/side=right.svg`, the references paint on the original side. SwiftDraw reverses the traversal and the tangent according to [the SVG 2 side attribute](https://www.w3.org/TR/SVG2/text.html#TextPathAttributes).
2. In `text/textPath/very-long-text.svg`, the references attach the green text to the end of the rendered run. SwiftDraw resumes at the path endpoint under [SVG 2 text path layout](https://www.w3.org/TR/SVG2/text.html#TextPathLayoutRules).
3. In [textpath-length.svg](../Samples.bundle/textpath-length.svg), the parent `text` sets the fitted width. Both references ignore that width. SwiftDraw applies [text length resolution](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm) to the path's characters. The [sample region checks](../Tools/Corpus/sample-regions.json) check both ends of each label.
4. Decoration metrics vary by renderer. In `text-decoration/with-paint-order-on-tspan.svg`, a nested span resets glyph painting. The underline keeps the declaring element's stroke-before-fill order. The resulting green center is visible in SwiftDraw and resvg. WebKit paints the whole underline blue. Other resvg fixtures have different line heights or baseline offsets even where all labels are present.

## Reproducing the visual review

The [external suite fetcher](../Tools/Corpus/README.md#external-test-suites) pins resvg 0.51.0 and verifies archive checksums. It can reuse cached downloads offline. Use a new report directory per revision to retain the PNGs. With macOS, a logged-in GUI and resvg installed, run from the repository root.

```sh
swift test -j 1 --filter 'Text|InlineReferenceTests|SVGGlyphLimitsTests|ColorGlyphTests|ForeignObjectTests'
swift build -j 1 --product swiftdrawcli
swift build -j 1 -c release --package-path Tools/swiftdraw-diff
python3 Tools/Corpus/fetch.py
diff_tool=Tools/swiftdraw-diff/.build/release/swiftdraw-diff
cli="$PWD/.build/debug/swiftdrawcli"
suite=.build/corpus-inputs/resvg/tests
"$diff_tool" report --swiftdraw-path "$cli" --scale 2 --jobs 1 --resvg --out .build/text-all "$suite/text"
tail -n +2 Tools/TextMetrics/reviewed.tsv | cut -f1 | while read -r svg
do
  mkdir -p ".build/text-review/$(dirname "$svg")"
  cp "$suite/$svg" ".build/text-review/$svg"
done
"$diff_tool" report --swiftdraw-path "$cli" --scale 2 --jobs 1 --resvg --out .build/text-focus .build/text-review
```

The [focused report](../Tools/TextMetrics/reviewed.tsv) preserves all 23 original text-bearing disagreements where the references agreed within 1%. Nineteen are under `text/`. The remaining four cover SVG links and hidden text references. The tables compare `c598f92` with `fe0df3b`, using debug macOS arm64 CLIs, Swift 6.4.2, macOS 27.2.1 WebKit, resvg 0.51.0 and 2× output. Each count is the number within 1% of that reference, followed by the mean visual difference. Rows overlap.

| Set | WebKit before | WebKit after | resvg before | resvg after |
|---|---:|---:|---:|---:|
| 23 reviewed images | 0 · 28.22% | 22 · 1.86% | 0 · 28.29% | 22 · 1.98% |
| 398 text images | 133 · 17.21% | 171 · 14.85% | 264 · 8.86% | 284 · 7.45% |
| 50 text paths | 23 · 15.04% | 36 · 8.64% | 22 · 13.46% | 32 · 6.73% |
| 24 decorations | 2 · 14.50% | 15 · 4.64% | 2 · 11.40% | 3 · 12.82% |

The number of text images outside both tolerances fell from 110 to 70. The decoration row shows why both references and targeted tests matter. A correctly restored line can increase the score against a renderer that places it elsewhere. At 2× the [combining-mark sample](../Samples.bundle/text-combining.svg) improved from 7.58% to 0.76% against WebKit. Font and shaping differences remain visible against resvg.
