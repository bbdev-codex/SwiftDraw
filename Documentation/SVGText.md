# SVG text in Apple-platform renderers

SwiftDraw shapes SVG labels with Core Text. Outline commands preserve vector text in scalable images and PDF output. Bitmap color glyphs such as emoji use bounded image layers. Installed fonts, embedded fonts and the platform's fallback fonts affect the result. See [native diagram labels](ForeignObject.md) for the separate XHTML subset.

## Text content and positioning

- [SVG positioning lists](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm)
  count Unicode code points. In `<text x="10 65 120 175">e&#x301;BC</text>`
  the accented e stays together at 10. B and C start at 120 and 175.
  Within a grapheme, the first position wins. Additional absolute coordinates
  are skipped, relative offsets accumulate for the following grapheme and the
  final rotation repeats. A single supplementary emoji occupies one slot.
  The [joined emoji in the sample](../Samples.bundle/text-scalar-positions.svg)
  occupies three. Nested spans can override individual list entries before
  the relative offsets are applied. The same cursor continues across a path.
- An `a` inside a text run contributes styled spans. Links never execute. A local `tref` includes descendant character data from the referenced element and uses the caller's style, following [SVG 1.1 text references](https://www.w3.org/TR/SVG11/text.html#TRefElement). The parser counts reference expansion and ignores external targets.
- Character positioning and `textLength` adjustment are shared by straight and curved runs. Core Text positions include vertical offsets for accents and vowel signs. Descendant coordinate lists take precedence over the enclosing lists.
- A position list continues across path boundaries. In `<text x="0 90"><textPath href="#p">A<tspan display="none">B</tspan></textPath>C</text>`, C starts at x=90. A span with `visibility="hidden"` keeps its slots. The character collector also keeps a combining mark in its own span separate from the base letter for positioning.
- A child of a hidden `text` element can restore `visibility="visible"`. In the [visibility sample](../Samples.bundle/text-visibility.svg), the hidden prefixes still position all four words in the same column. Zero opacity keeps the space but suppresses the entire span, including explicitly visible descendants. A subtree with `display="none"` reserves no space.
- Text bounds include shifted character cells. In `<text y="32" dy="0 60">AB</text>`, B extends the box 60 units downward. For vertical text, `dx` can widen the box. [Text on a path](#one-box-for-a-whole-label) shares one box across straight and curved sections.
- A `textPath` can use inline path data or refer to local SVG geometry. Relative font units use the path's computed font size. At `font-size="24"`, `startOffset="2em"` gives 48 user units before [pathLength calibration](https://www.w3.org/TR/SVG2/paths.html#PathLengthAttribute). SwiftDraw approximates one `ex` as half an `em`. Percentages always use the measured path. Multiple paths and intervening straight runs retain source order.
- Solid underlines, overlines and line-through strokes accept SVG presentation attributes, stylesheets and inline CSS. Each line keeps the declaring text element's paint, font and paint order. A child that declares a new underline replaces only that line. Geometry follows the glyph cells on a curve. See [SVG 2 text decoration](https://www.w3.org/TR/SVG2/text.html#TextDecoration). The shorthand can name a style, thickness and colour, as in `underline dotted red`. SwiftDraw then draws a solid line in the paint of the text, as WebKit does. Dashed, dotted, wavy and double lines, their thickness and their colour are outside this subset.
- `text-transform` takes `uppercase`, `lowercase` and `capitalize` from style sheets and inline CSS. The change comes before shaping, so position lists count the new characters, as in WebKit. SVG 2 counts the original ones. The two differ only where a capital takes more letters, such as `ß`. Labels in a `foreignObject` ignore the property.
- The opacity of a span multiplies that of its fill and stroke. Where the glyphs of one span overlap, the result is darker than that of a group.
- White space follows `white-space`, else `xml:space`, of the `text` element and its spans. CSS would also inherit a value from the root or a group. Browsers start each `text` afresh, and files from Illustrator preserve white space on their root, so SwiftDraw does the same. The [text styles sample](../Samples.bundle/text-styles.svg) covers these four points.
- Text arithmetic can exceed the coordinate range even with syntactically valid input. The renderer reports a missing-content diagnostic and omits the unusable label. Valid siblings still render. [Resource limits](ResourceLimits.md) also bound text shaping and outline expansion.

### Fitting nested spans

SwiftDraw resolves [nested lengths](https://www.w3.org/TR/SVG2/text.html#TextElementTextLengthAttribute)
from the inside out. A child fitted to 56 units in a 168-unit line
leaves 112 for the other letters and the gaps around it. The
[spaced and scaled examples](../Samples.bundle/text-length-nested-spans.svg)
show both adjustments beside independently positioned controls.

* `spacing` changes the gaps between visual neighbors. `spacingAndGlyphs`
  also scales the unfitted letters. If a child takes all the room or
  more, outer gaps can become negative so the other letters stay visible.
* A single letter under `spacing` keeps its advance. A parent with only
  one fitted child has no intervening gap to adjust.
* Bidirectional reordering can put a sibling inside a fitted child.
  SwiftDraw groups overlapping visual intervals, keeping the original
  moves and fitted internal gaps together.
* A length crossing an absolute position that starts another chunk is
  skipped. Descendants within one chunk can still fit. The trailing
  gap after a spaced span follows the existing resvg convention when
  the next letter is outside the fit. See the
  [SVG working group discussion](https://github.com/w3c/svgwg/issues/899).

### Script placement

For `baseline-shift="super"` or `"sub"` on a span or text path, the
[parent's font](https://www.w3.org/TR/css-inline-3/#propdef-baseline-shift)
determines how far the baseline moves. SwiftDraw reads the first
available face's OS/2 offsets and scales them by the parent's font size.
With no usable metrics, superscripts rise by one third of that size
and subscripts drop by one fifth. Each further shift adds to the
existing offset. Changing the font inside a shifted span leaves its
outer baseline in place. Explicit lengths and percentages use the
declaring span's own size.

In [the example with an embedded font](../Samples.bundle/text-script-metrics.svg),
the exponent rises 18 units, the power on that exponent rises another
9, and the 2 in H₂O drops 5.6. This placement also applies to the
decoration, painted outlines and bounds of a curved label.

### Missing label content

An unresolved `tref` or a `textPath` without usable geometry can remove
part or all of a label. SwiftDraw reports `.missingContent` when the
affected text is selected for drawing and visible. An unused definition,
an unselected `switch` branch or a hidden label does not trigger this
diagnostic. An empty reference to an existing element contributes no
characters. [Labels behind a zero-opacity group](../Samples.bundle/transparent-labels.svg)
can still contribute geometry to an enclosing filter. Their missing text
and unsupported XHTML do not count as lost paint. Each visible use of
the same label is checked separately. Opacity has no effect on a text
silhouette used as a clip. The parser still enforces
[resource limits](ResourceLimits.md) while resolving references.

## One box for a whole label

[SVG 2 §11.2](https://www.w3.org/TR/SVG2/text.html#TextElement) uses
the entire `text` element for effects in `objectBoundingBox` units.
The [TIDE sample](../Samples.bundle/textpath-bounds.svg) pairs those
effects with fixed edges 200 units to the right. The top row should
show just **TI** in blue. The second should show just **DE** in orange.
On the curve, the color should change once between the I and the D.
Changing opacity on the second span must not restart the gradient.

SwiftDraw measures [glyph cells](https://www.w3.org/TR/SVG2/coords.html#BoundingBoxes)
using shaped advances and Core Text ascent and descent. It turns each
cell with the path and any enclosing group before combining the boxes.
Hidden text keeps its position. Cells off the end of an open guide do
not count. A filter can use the full box even when the trailing span
is hidden. Fonts and shaping can still change the measured edges.

For a single section, fills and filters reuse the placed cells. For
multiple sections that need a common box, SwiftDraw measures them
once on demand. It releases each flattened path as it goes. This
additional pass consumes shaping and path subdivision budgets.
Solid text with a plain stroke or underline needs no extra pass.
Clips and masks measure their target independently. If the measurement
budget runs out midway through a label, they cannot use that incomplete
box to crop the remaining letters.

## Text on a closed path

To center a label across the starting point of a circular path, close the path with `Z` and set `text-anchor="middle"`. The [compass example](../Samples.bundle/text-closed-path.svg) centers “NORTHERN SKY” there. “SOUTHERN SKY” uses `side="right"` and `startOffset="150%"` to read upright inside the lower arc. Both labels should be complete.

For a [single closed subpath](https://www.w3.org/TR/SVG2/text.html#TextPathAttributes), SwiftDraw wraps the offset and allows one turn. A centered label can occupy half the circumference on either side of its anchor. Start and end anchors allow a full turn in the appropriate reading direction. The [SVG 2 layout algorithm](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm) clips by glyph midpoint. An open path whose endpoints coincide remains open. A path with more than one subpath also retains its original limits.

Straight text after a `textPath` resumes at [the path endpoint](https://www.w3.org/TR/SVG2/text.html#TextPathLayoutRules) unless it supplies its own position. On a closed loop the endpoint moves with `startOffset`. In the [continuation example](../Samples.bundle/textpath-continuation.svg), the dotted line marks the endpoint of three open curves. The second half of “bookcase” starts there in the first row, one space later in the second row and three spaces later in the last row. Whitespace between two paths alone creates no extra run in the default collapsing mode.

## Spaces before a text path

In [the station diagram](../Samples.bundle/textpath-mixed.svg), the words
“Central Station” are centered at x = 190 together with one space after
the closing `tspan`. The words have font size 14. The space inherits size
20 from the surrounding `text`, moving the visible word shapes about
three units to the left. To center just the words, place the following
`textPath` immediately after `</tspan>` without a gap.

The [SVG 2 text layout algorithm](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm)
lays out the line before applying the anchor for each chunk. A new
`textPath` starts a separate chunk. A space between the two labels is
still inside the line. Under [ordinary whitespace collapsing](https://www.w3.org/TR/css-text-3/#white-space-processing),
the indentation before the path contributes one space in the style
where it occurred. It also consumes one slot in character position
lists. A path with no addressable text contributes no such boundary.
Content hidden by `visibility` can still occupy space. Content excluded
by `display="none"` cannot. For example, in
`A <tspan display="none">X</tspan> B` the two gaps collapse into one.
The same rule applies when a style sheet suppresses the span.

[CSS whitespace processing](https://www.w3.org/TR/css-text-3/#white-space-phase-1)
ignores bidirectional controls. SwiftDraw keeps the controls in order
for shaping. A direction mark between two collapsible spaces does not
give the second space any width. The same holds for a soft hyphen in
this single-line layout. An explicitly preserved space still counts.

The [three-row example](../Samples.bundle/textpath-separator.svg) puts
the first two labels in the same place. One uses indentation and the
other preserves one authored space. The third has no gap. Compare the
[edge and path checks](../Tools/Corpus/README.md#spaces-before-a-path).

## Language and font fallback

Set [`lang` or `xml:lang`](https://www.w3.org/TR/SVG2/struct.html#LangSpaceAttrs) on an SVG element, text span or XHTML label to select localized forms. The value inherits through descendants, including XHTML inside a `foreignObject`. An empty tag clears the inherited language. The XML spelling takes precedence when both are present. The parser accepts ASCII language tags up to 255 bytes with subtags of one to eight characters and leaves language matching to the platform.

The [regional forms sample](../Samples.bundle/text-language.svg) repeats the same six characters with Simplified Chinese, Japanese and Traditional Chinese tags. Compare the diagonal stroke in 刃 and the upper part of 骨. The renderer supplies [the Core Text language attribute](https://developer.apple.com/documentation/coretext/kctlanguageattributename) during measurement, glyph selection and outline creation. Exact glyphs depend on the selected font and available fallback faces. A language tag does not select a conditional `switch` branch or change the system language.

### Matching families and faces

Font selection follows [CSS family name matching](https://www.w3.org/TR/css-fonts-4/#localized-name-matching).
In an SVG stylesheet, `Gauge` and `gAuGe` select the same declared family. Folded
names preserve the original Unicode normalization. Multiple faces of a family
stay in document order. An unquoted `SERIF` selects a generic family, while
`"SERIF"` can select a declared face with that name.

For installed fonts, the renderer verifies the name returned by Core Text before
accepting a substitution. It uses the system's spelling to choose the face that
matches the requested slant and weight. A named PostScript face keeps its style.
On iOS, Core Text supplies Times New Roman for the default Times alias. An
unavailable first choice still allows the next installed family in the list.
Installed faces, metrics, shaping and fallback glyphs can differ between platforms.
Embed a suitable font when the exact face is important.

The macOS regression checks use Times. The iOS metric checks use known tables
from the packaged Silkscreen font and the shaping test uses Roboto. Other tests
check all four installed Times variants on iOS, including the absence of
synthetic bold and italic. The renderer disables automatic font activation and, where the option exists,
automatic downloads.

### Repeated color glyphs

SwiftDraw rasterizes an emoji once and reuses its PNG across rotations, changes of paint, line breaks and path sections in a single `text` element or XHTML label. A horizontal stretch changes the displayed width. A new glyph or font size needs a separate bitmap. The cache keeps up to eight Core Text faces, then starts over. It lasts only for that label.

Every new source bitmap counts against the [surface pixel budget](ResourceLimits.md), including a bitmap recreated after eviction. Every placement still consumes drawing work. Decoded PNGs also count against the image limits. A label with 32 copies of the same rotated emoji at 18 units fits a 32,768-pixel source budget in the [native tests](../SwiftDraw/Tests/LayerTree/LayerTree.ColorGlyphTests.swift).

The same bitmap can have different offsets from the baseline on macOS and
iOS. Compare each rendering with a Core Text line on that platform. For
example, the Apple Color Emoji face used for 🌍 at 30 points on macOS
27.2.1 and the iOS 27.2 simulator had matching glyph pixels. Its iOS
bounds placed the picture 0.5 points farther right and 0.75 points lower
in SVG coordinates.

Run `swift test -j 1 --filter ColorGlyphTests` on Mac. The horizontal
placement check shapes four fallback glyphs in Helvetica and draws the
reference with `CTLineDraw`. At 4× it checks for visible color, compares
the center of opacity on each axis within one pixel and compares total
opacity within 2%. Moving the SVG baseline by 0.75 points in a control
run moved all four centers by three pixels and failed all four cases.
The separate rotation, path, vertical and stretch tests exercise their
own layout rules.

## Bidirectional labels

SVG uses a left-to-right base direction by default. For a right-to-left paragraph, set `direction="rtl"` on `text` or an ancestor. This also places `text-anchor="start"` at the right edge of a horizontal line. In the [mixed diagram example](../Samples.bundle/text-bidi.svg), read the numbers and units in the first two lines, then check that the override reads “321 CBA” from left to right.

- Core Text resolves the visual order of runs, including digits, punctuation and fallback fonts. [`unicode-bidi`](https://www.w3.org/TR/css-writing-modes-3/#unicode-bidi) accepts `normal`, `embed`, `isolate`, `plaintext`, `bidi-override` and `isolate-override`. Only `plaintext` lets the first strong letter select the base direction. The two override modes force the direction even for strong letters.
- [SVG positioning lists](https://www.w3.org/TR/SVG2/text.html#TextElement) refer to the logical text. During visual layout, each cluster keeps its paint, rotation and relative offsets. Absolute coordinates start a new chunk. A single leading `dx` or `dy` on that chunk moves the whole line, preserving the common `<tspan x="…" dy="…">` convention. A list of several offsets follows the individual letters. Width fitting uses the gaps between visual neighbors.
- A bold number or a separate language tag should leave the surrounding words in the same visual order. In the [styled distance example](../Samples.bundle/text-bidi-styles.svg), the first three rows should start visually with “23”. The last three should start visually with “km”. SwiftDraw shapes a mixed-direction horizontal chunk as one Core Text paragraph. A change of font, size or language can change the glyphs in a run while preserving its place in that paragraph.
- Embedded, isolated and overridden spans keep their enclosing direction through nested paint changes. SwiftDraw inserts the corresponding [Unicode direction controls](https://www.w3.org/TR/css-writing-modes-3/#unicode-bidi) during shaping. Those controls take no space in the SVG positioning lists. An absolute coordinate starts a new chunk and reopens any active spans. Vertical orientation changes still separate shaping runs.
- A literal direction mark in pasted text still influences shaping. SwiftDraw excludes these controls and unused soft hyphens from the [list of addressable characters](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm). In `<text x="16 90 150">3&#x200E;km</text>`, “k” starts at x=90 and “m” at x=150. An invisible mark adds no extra letter spacing.

An Arabic word keeps its joining forms when a list of rotations separates its letters. Each glyph turns around its own position while the baseline advances stay unchanged. Large angles can make adjacent letters overlap. To rotate a complete word as a unit, apply a transform to the text element.

## Vertical writing

Set `writing-mode="vertical-rl"` or `writing-mode="vertical-lr"` on `text` or an ancestor. [Legacy SVG aliases](https://www.w3.org/TR/css-writing-modes-3/#svg-writing-mode) such as `tb` and `tb-rl` are accepted. Each explicitly placed column uses the same layout in both vertical modes. Authors position additional columns using `x` and `y`. Automatic wrapping and column progression via CSS `inline-size` are outside the current subset.

The [mixed-column example](../Samples.bundle/text-vertical.svg) combines upright and sideways glyphs. Choose one of three [text orientations](https://www.w3.org/TR/css-writing-modes-3/#text-orientation) for a label or span.

- `mixed` uses the [Unicode Vertical_Orientation property](https://www.unicode.org/reports/tr50/) of the first scalar in each grapheme. Japanese corner brackets and kana use [Core Text vertical forms](https://developer.apple.com/documentation/coretext/kctverticalformsattributename). Latin letters advance sideways. Older systems without this Unicode property fall back to script and emoji ranges.
- `upright` gives horizontal scripts a cell per grapheme in logical order. Accents stay attached to their base and cursive characters take isolated forms. The renderer keeps the original shapes of Latin letters even in fonts that pre-rotate them for native mixed-orientation text.
- `sideways` turns a horizontally shaped run clockwise. A `tspan` can override its characters' orientation while sharing its enclosing line's writing mode. The old `glyph-orientation-vertical` accepts `auto`, `0` and `90`, including `deg` units for the angles.

The [vertical path sample](../Samples.bundle/text-vertical-path.svg) combines a centered curved label and three columns positioned with `tspan`. Vertical anchoring and `textLength` use the column height. Absolute `y` and relative `dy` move along a vertical text path. Absolute `x` is ignored on the curve and `dx` moves across the baseline. Outside paths, both coordinate lists use physical document axes.

## Reference differences worth checking

1. In `text/textPath/side=right.svg`, the references paint on the original side. SwiftDraw reverses the traversal and the tangent according to [the SVG 2 side attribute](https://www.w3.org/TR/SVG2/text.html#TextPathAttributes).
2. In `text/textPath/very-long-text.svg`, the references attach the green text to the end of the rendered run. SwiftDraw resumes at the path endpoint under [SVG 2 text path layout](https://www.w3.org/TR/SVG2/text.html#TextPathLayoutRules).
3. In [textpath-length.svg](../Samples.bundle/textpath-length.svg), the parent `text` sets the fitted width. Both references ignore that width. SwiftDraw applies [text length resolution](https://www.w3.org/TR/SVG2/text.html#TextLayoutAlgorithm) to the path's characters. The [sample region checks](../Tools/Corpus/sample-regions.json) check both ends of each label.
4. Decoration metrics vary by renderer. In `text-decoration/with-paint-order-on-tspan.svg`, a nested span resets glyph painting. The underline keeps the declaring element's stroke-before-fill order. The resulting green center is visible in SwiftDraw and resvg. WebKit paints the whole underline blue. Other resvg fixtures have different line heights or baseline offsets even where all labels are present.
5. In `writing-mode/tb-with-alignment.svg` and `lengthAdjust/vertical.svg`, check the endpoints against the requested anchor and fitted length. WebKit can offset a centered or end-anchored column. In `writing-mode/on-tspan.svg` it changes the writing mode within a line.
6. SwiftDraw uses [vertical font metrics](https://www.w3.org/TR/css-writing-modes-3/#vertical-font-features) when the requested face supplies them. A font without a vertical metrics header uses the primary ascent and descent to space its cells. At a 64-point font size, the local PingFang and Songti faces have 64-point natural vertical advances. In our WebKit comparison the same glyphs advanced by about 90 points. The references also differ on Japanese punctuation placement and on font fallback for Arabic, CJK and emoji.
7. In the compass example, WebKit and resvg show only “RN SKY” at the top and no label at the bottom. In the continuation example both begin the second word beyond the dotted line even in the joined row. Check the path endpoints and visible words independently of the pixel scores.
8. In the direction-mark example above, WebKit 22625.2.8.11.9 and resvg 0.51.0 both start “km” at x=150. Delete `&#x200E;` and compare the two placements. Both rows should put each visible character at the same coordinate. For `startOffset="2em"` on a 24-unit path label, WebKit places the first letter near the start of the path. SwiftDraw and resvg start it 48 units along the path.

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

### Vertical text comparison

Using the same tools at 2×, the vertical run compares `fe0df3b` and `2bb03d1`. The 32 cases include all SVGs under the external `text/` suite containing `writing-mode` or `orientation`, including horizontal aliases. To reproduce just this subset, run the following after the fetch step above.

```sh
find "$suite/text" -name '*.svg' -exec grep -lE 'writing-mode|orientation' {} + | while IFS= read -r svg
do
  name="${svg#"$suite/text/"}"
  mkdir -p ".build/vertical-text/$(dirname "$name")"
  cp "$svg" ".build/vertical-text/$name"
done
"$diff_tool" report --swiftdraw-path "$cli" --scale 2 --jobs 1 --resvg --out .build/vertical-report .build/vertical-text
```

| Set | WebKit before | WebKit after | resvg before | resvg after |
|---|---:|---:|---:|---:|
| 32 writing mode and orientation cases | 8 · 31.84% | 20 · 11.22% | 8 · 31.84% | 8 · 25.63% |
| 398 text images | 171 · 14.85% | 183 · 13.20% | 284 · 7.45% | 284 · 6.95% |

Images outside both tolerances fell from 70 to 58. Two resvg differences increased by more than half a percentage point. In `color-font/writing-mode=tb.svg`, resvg shows missing-glyph boxes and SwiftDraw restores the second pair of emoji in a column. In `direction/rtl-with-vertical-writing-mode.svg`, both references clip the word at opposite edges. SwiftDraw places its end at the requested y coordinate. Japanese punctuation, rotated mixed-script labels and complex text paths still show visible differences.

Run the [sample region checks](../Tools/Corpus/README.md#text-and-label-samples) at 1×, 2× and 3×. On each run SwiftDraw and WebKit passed all 27 checks for the two vertical samples. resvg passed 18, with a missing final column, overlapping labels and missing-glyph boxes. For the vertical path sample, WebKit and SwiftDraw matched at every scale. For the mixed columns, the 2× WebKit difference was 22.75%. The right column differs in the placement of punctuation and the vertical offsets of the surrounding glyphs. Review both the PNGs and the position checks.

### Mixed-direction comparison

The following subset selects all 24 files under the pinned resvg text directory containing Hebrew or Arabic characters, `direction` declarations or `unicode-bidi`. Compare reports at 2× as above.

```sh
python3 - "$suite/text" <<'PY'
import pathlib, re, shutil, sys

root = pathlib.Path(sys.argv[1])
pattern = re.compile(r'[\u0590-\u08ff]|direction\s*[=:]|unicode-bidi')
for source in root.rglob("*.svg"):
    if pattern.search(source.read_text(encoding="utf-8")):
        target = pathlib.Path(".build/bidi-text") / source.relative_to(root)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
PY
"$diff_tool" report --swiftdraw-path "$cli" --scale 2 --jobs 1 --resvg --out .build/bidi-report .build/bidi-text
```

Compared with `6e8f797`, the mean difference against WebKit moved from 20.93% to 20.49%, and against resvg from 32.60% to 31.83%. Eight images are now within 1% of WebKit, up from seven. Glyph and font differences put all 24 outside 1% against resvg. The most informative cases are these.

- `text/bidi-reordering.svg`, `unicode-bidi/bidi-override.svg` and `textLength/arabic-with-lengthAdjust.svg` now match WebKit at 0.00%. The previous differences were 27.32%, 8.84% and 42.71%.
- `tspan/bidi-reordering.svg` improves from 17.98% to 8.25% against WebKit. The colored Arabic span shares cursive forms with its uncolored neighbor. The [native layout tests](../SwiftDraw/Tests/LayerTree/LayerTree.TextBidiTests.swift) compare the glyphs to shaping the full word at once.
- In `text-anchor/arabic-with-dx.svg` and `text-decoration/underline-with-dy-on-arabic.svg`, the old paint order matched WebKit exactly. Those differences increase to 32.89% and 32.23%. In the first case WebKit overlaps letters. In the second it breaks a word into two parts and lays them out in source order. SwiftDraw keeps each list entry with the corresponding logical character through [bidirectional reordering](https://www.w3.org/TR/SVG2/text.html#TextElement).
- The [mixed diagram](../Samples.bundle/text-bidi.svg) should have a red bet second from the right. In our WebKit image the three letters on its left are reversed. The two mixed units, the directional override and the fitted word agree.

### Independent checks for language, reading order and closed paths

The [sample region commands](../Tools/Corpus/README.md#text-and-label-samples) include 26 checks for the language, mixed-direction and compass samples. At all three pixel scales, the pre-language renderer from `0f5badd` passed 13. It missed four regional strokes, six reading-order checks and three parts of the compass labels. The renderer at `575e9ec` passed all 26. WebKit passed 23 and resvg passed 17. The compass alone illustrates the limit of pixel comparisons. At 2×, WebKit and resvg differed by only 0.20% while both omitted the same parts of the labels.

At the same scale, all 50 external `textPath` cases kept their previous match counts compared with `600a1d3`. Thirty-seven were within 1% of WebKit and 32 within 1% of resvg. The mean difference stayed at 7.30% against WebKit and moved from 6.88% to 6.82% against resvg. To reproduce the comparison, run the report command above against `"$suite/text/textPath"` using each CLI.

### Styled numbers and units

The [distance labels](../Samples.bundle/text-bidi-styles.svg) repeat one phrase with a bold number or separate language tags. Eight [region checks](../Tools/Corpus/sample-regions.json) test whether the number and unit stay in the same visual order as in the plain row for each base direction. The green checks use a narrow tolerance to exclude antialiased edges of the blue letters.

Run the [sample commands](../Tools/Corpus/README.md#text-and-label-samples) with the SVG from `3c0cbec` and pass `--swiftdraw-path` with the CLI for each revision. On macOS 27.2.1 (26B131), the debug arm64 CLI at `575e9ec` passed one of eight checks at 1×, 2× and 3×. The CLI at `3c0cbec` and WebKit 22625.2.8.11.9 passed all eight at every scale. resvg 0.51.0 passed five at 1× and six at 2× and 3×. Font smoothing was off.

At 2× the whole-image difference fell from 36.57% to 5.72% against WebKit and from 46.93% to 44.62% against resvg. The two references differed by 45.99%. Small glyph offsets still affect the pixel scores, so inspect the order and letter shapes as well as the measurements.
