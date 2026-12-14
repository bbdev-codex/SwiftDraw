// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeTextBidiTests {
    typealias Builder = LayerTree.Builder

    private func layout(_ body: String) throws -> (Builder, DOM.Text, Builder.State) {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="400" height="200" font-size="22" font-family="Helvetica">
                  \(body)
                </svg>
                """
        )
        let builder = Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        let text = try #require(svg.childElements.first as? DOM.Text)
        return (builder, text, builder.createState(for: text, inheriting: root))
    }

    @Test
    func inlineContextEndsAtItsClosingTag() throws {
        let (builder, text, state) = try layout(
            """
            <text>A<tspan unicode-bidi="bidi-override" direction="rtl">B<tspan fill="red">C</tspan></tspan>D</text>
            """
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        #expect(items.map(\.state.unicodeBidi) == [.normal, .override, .override, .normal])
        #expect(items.map(\.state.direction) == [.ltr, .rtl, .rtl, .ltr])
    }

    @Test
    func nestedScopesSurvivePaintChangesAndCloseAtTheirOwnBoundary() throws {
        let (builder, text, state) = try layout(
            """
            <text>A<tspan unicode-bidi="isolate" direction="rtl">ב<tspan fill="blue">ג</tspan><tspan
              unicode-bidi="bidi-override" direction="ltr">D</tspan></tspan><tspan
              unicode-bidi="isolate" direction="rtl">ה</tspan>F</text>
            """
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        try #require(items.count == 6)
        let outer = try #require(items[1].style.scope)
        let inner = try #require(items[3].style.scope)
        let sibling = try #require(items[4].style.scope)
        #expect(items[0].style.scope == nil)
        #expect(items[2].style.scope === outer)
        #expect(items[5].style.scope == nil)
        #expect(Builder.TextBidiScope.transition(from: nil, to: inner) == "\u{2067}\u{202D}")
        #expect(Builder.TextBidiScope.transition(from: inner, to: outer) == "\u{202C}")
        #expect(Builder.TextBidiScope.transition(from: inner, to: sibling) == "\u{202C}\u{2069}\u{2067}")
        #expect(Builder.TextBidiScope.transition(from: sibling, to: nil) == "\u{2069}")
    }

    @Test
    func visualOrderKeepsLigaturesAndDuplicateGlyphIndicesTogether() throws {
        let run = Builder.ShapedRun(
            fontName: "RTL",
            glyphs: [
                .init(glyph: 1, x: 0, advance: 8, index: 3),
                .init(glyph: 2, x: 8, advance: 7, index: 1),
                .init(glyph: 3, x: 8, advance: 0, index: 1),
                .init(glyph: 4, x: 15, advance: 6, index: 0),
            ],
            rightToLeft: true
        )
        var order = [Int]()
        let characters = Builder.makeShapedCharacters([run], for: Array("אבגד")) { order = $0 }
        #expect(order == [3, 1, 2, 0])
        try #require(characters.count == 4)
        #expect(characters[1].glyphs.map(\.glyph) == [2, 3])
        #expect(characters[2].glyphs.isEmpty)
    }

    @Test
    func separateCombiningMarkKeepsItsVisualOrigin() throws {
        let run = Builder.ShapedRun(
            fontName: "RTL",
            glyphs: [
                .init(glyph: 2, x: 0, advance: 8, index: 2),
                .init(glyph: 3, x: 9, y: -2, advance: 0, index: 1),
                .init(glyph: 1, x: 8, advance: 5, index: 0),
            ],
            rightToLeft: true
        )
        var order = [Int]()
        let characters = Builder.makeShapedCharacters([run], for: ["א", "\u{05B0}", "ב"], visualOrder: true) {
            order = $0
        }
        #expect(order == [2, 1, 0])
        try #require(characters.count == 3)
        let mark = try #require(characters[1].glyphs.first)
        #expect(mark.offset.x.isApproximately(1, tolerance: 0.001))
        #expect(mark.offset.y.isApproximately(2, tolerance: 0.001))
        #expect(characters.allSatisfy { $0.visualOffset == 0 })
    }

    @Test(arguments: ["&#x200E;", "&#x200F;", "&#x061C;", "&#x00AD;", "<tspan>&#x2066;&#x2069;</tspan>"])
    func discardedControlsTakeNoPositionsOrLengthSlots(_ mark: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="10 90 140" y="4 7" dx="2 3" dy="1 6" rotate="11 22" textLength="80">A\(mark)B</text>
            """
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        #expect(items.map(\.character) == ["A", "B"])
        #expect(items.map(\.x) == [10, 90])
        #expect(items.map(\.y) == [4, 7])
        #expect(items.map(\.dx) == [2, 3])
        #expect(items.map(\.dy) == [1, 6])
        #expect(items.map(\.rotate) == [11, 22])
        #expect(builder.makeTextLengths(for: text, with: state).map(\.range) == [0..<2])
    }

    @Test
    func literalControlsPreserveUTF16OffsetsAcrossFontChanges() throws {
        let (builder, text, state) = try layout(
            "<text>🌏&#x2067;א<tspan font-size='15'>ב&#x2069;</tspan>C</text>"
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        try #require(items.count == 4)
        var buffer = Builder.TextShapingBuffer()
        buffer.append(items[..<2])
        #expect(buffer.text == "🌏\u{2067}א")
        buffer.finishRun()
        buffer.append(items[2...])
        #expect(buffer.text == "ב\u{2069}C")
        #expect(buffer.sourceIndices == [0, 1, -1, 2, 3, -1, 4])
    }

    #if canImport(CoreText)
    @Test(arguments: ["BC", "B<tspan font-weight='bold'>C</tspan>"], [false, true])
    func literalOverridesReorderGlyphsAndKeepAuthoredRotations(_ contents: String, path: Bool) throws {
        let (builder, text, state) = try layout(
            """
            <text x="10" rotate="1 2 3 4">A&#x202E;\(contents)&#x202C;D</text>
            """
        )
        let runs = builder.makeTextChunks(for: text, with: state, onPath: path).flatMap(\.runs)
        #expect(runs.map(\.string) == ["A", "C", "B", "D"])
        #expect(runs.map(\.rotate) == [1, 3, 2, 4])
        #expect(runs.allSatisfy { $0.glyphs?.count == 1 })
    }

    @Test(arguments: ["&#x00AD;", "&#x200E;"])
    func discardedCharactersAddNoLetterSpacing(_ mark: String) throws {
        func advance(_ content: String) throws -> LayerTree.Float {
            let (builder, text, state) = try layout("<text letter-spacing='9'>\(content)</text>")
            let chunks = builder.makeTextChunks(for: text, with: state)
            return try #require(chunks.first?.runs.first?.advance)
        }
        let plain = try advance("AB")
        let marked = try advance("A\(mark)B")
        #expect(marked.isApproximately(plain, tolerance: 0.001))
    }

    @Test(
        arguments: [
            ("", true), ("direction='ltr'", true), ("direction='rtl'", false),
            ("unicode-bidi='plaintext'", false),
        ] as [(String, Bool)]
    )
    func onlyPlaintextInfersBaseDirectionFromTheFirstStrongLetter(_ style: String, _ hebrewFirst: Bool) throws {
        let (builder, _, state) = try layout("<text \(style)>אב xy</text>")
        let runs = Builder.makeShapedText("אב xy", with: builder.makeTextAttributes(with: state))
        let indices = runs.flatMap(\.glyphs).map(\.index)
        let hebrew = try #require(indices.firstIndex(of: 0))
        let latin = try #require(indices.firstIndex(of: 3))
        let secondHebrew = try #require(indices.firstIndex(of: 1))
        let secondLatin = try #require(indices.firstIndex(of: 4))
        #expect((hebrew < latin) == hebrewFirst)
        #expect(secondHebrew < hebrew)
        #expect(secondLatin > latin)
    }

    @Test(arguments: ["bidi-override", "isolate-override"])
    func rightToLeftOverrideReversesLatinGlyphOrder(_ mode: String) throws {
        let (builder, _, state) = try layout("<text direction='rtl' unicode-bidi='\(mode)'>ABC</text>")
        let runs = Builder.makeShapedText("ABC", with: builder.makeTextAttributes(with: state))
        #expect(runs.flatMap(\.glyphs).map(\.index) == [2, 1, 0])
    }

    @Test(arguments: [false, true])
    func offsetsRotationsAndPaintTravelWithTheirLetters(_ path: Bool) throws {
        let (builder, text, state) = try layout(
            """
            <text x="40" dx="2 4 6" dy="1 3 5" rotate="10 20 30"><tspan fill="red">א</tspan>בג</text>
            """
        )
        let chunks = builder.makeTextChunks(for: text, with: state, onPath: path)
        try #require(chunks.count == 1)
        let runs = chunks[0].runs
        try #require(runs.count == 3)
        #expect(runs.map(\.string) == ["ג", "ב", "א"])
        #expect(runs[0].state.fill == runs[1].state.fill)
        #expect(runs[2].state.fill != runs[0].state.fill)
        for (index, angle) in [30, 20, 10].enumerated() {
            #expect(runs[index].rotate.isApproximately(LayerTree.Float(angle), tolerance: 0.001))
            #expect((runs[index].glyphs?.first?.pathMidpoint != nil) == path)
        }
        #expect(runs[0].origin.x.isApproximately(46, tolerance: 0.001))
        #expect(runs[1].origin.x.isApproximately(50 + runs[0].advance, tolerance: 0.001))
        #expect(runs[2].origin.x.isApproximately(runs[1].origin.x + runs[1].advance + 2, tolerance: 0.001))
        #expect(runs[0].origin.y.isApproximately(5, tolerance: 0.001))
        #expect(runs[1].origin.y.isApproximately(8, tolerance: 0.001))
        #expect(runs[2].origin.y.isApproximately(9, tolerance: 0.001))
    }

    @Test(arguments: ["spacing", "spacingAndGlyphs"])
    func fittedAdvancesUseGapsInPaintOrder(_ method: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="30" dx="10 4 -2" textLength="160" lengthAdjust="\(method)">אבג</text>
            """
        )
        let run = try #require(builder.makeTextChunks(for: text, with: state).first?.runs.first)
        #expect(run.string == "גבא")
        #expect(run.origin.x.isApproximately(28, tolerance: 0.001))
        #expect(run.advance.isApproximately(160, tolerance: 0.001))
        let glyphs = try #require(run.glyphs)
        let shaped = Builder.makeShapedText("אבג", with: builder.makeTextAttributes(with: state))
        #expect(glyphs.map(\.glyph) == shaped.flatMap(\.glyphs).map(\.glyph))
    }

    @Test(arguments: ["", "letter-spacing='5'"])
    func leadingRelativeLineOffsetMovesTheWholeChunk(_ spacing: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="30" y="40" \(spacing)>אבג<tspan x="50" dy="35">דהו</tspan></text>
            """
        )
        let chunks = builder.makeTextChunks(for: text, with: state)
        try #require(chunks.count == 2)
        let second = try #require(chunks[1].runs.first)
        #expect(second.origin.x.isApproximately(50, tolerance: 0.001))
        #expect(second.origin.y.isApproximately(75, tolerance: 0.001))
        if spacing.isEmpty {
            #expect(second.glyphs == nil)
            #expect(second.string == "דהו")
        } else {
            let glyphs = try #require(second.glyphs)
            #expect(glyphs.count == 3)
            #expect(glyphs.allSatisfy { $0.position.y.isApproximately(75, tolerance: 0.001) })
            #expect(second.string == "והד")
        }
    }

    @Test
    func relativeArabicShiftMovesTheUnderlineWithTheVisuallyFollowingLetters() throws {
        let (builder, text, state) = try layout(
            """
            <text x="40" y="80" dy="0 0 50" text-decoration="underline">مفتاح</text>
            """
        )
        let runs = builder.makeTextChunks(for: text, with: state).flatMap(\.runs)
        try #require(runs.count == 2)
        #expect(runs.map(\.string) == ["حا", "تفم"])
        #expect(runs[0].origin.y.isApproximately(80, tolerance: 0.001))
        #expect(runs[1].origin.y.isApproximately(130, tolerance: 0.001))
        #expect(runs.allSatisfy { !$0.state.decorationPaints.isEmpty })
        let reference = Builder.makeShapedText("مفتاح", with: builder.makeTextAttributes(with: state))
        #expect(runs.compactMap(\.glyphs).flatMap { $0 }.map(\.glyph) == reference.flatMap(\.glyphs).map(\.glyph))
    }

    @Test(arguments: [("start", 0), ("middle", 0.5), ("end", 1)] as [(String, LayerTree.Float)])
    func arabicOffsetsTravelWithTheLettersBeforeAnchoring(_ anchor: String, _ fraction: LayerTree.Float) throws {
        let (builder, text, state) = try layout(
            """
            <text x="100" y="50" dx="10 20 -10" text-anchor="\(anchor)" font-family="Amiri" font-size="32">ادر</text>
            """
        )
        let chunk = try #require(builder.makeTextChunks(for: text, with: state).first)
        let placed = chunk.runs.compactMap(\.glyphs).flatMap { $0 }
        let shaped = Builder.makeShapedText("ادر", with: builder.makeTextAttributes(with: state)).flatMap(\.glyphs)
        try #require(shaped.map(\.index) == [2, 1, 0])
        try #require(placed.map(\.glyph) == shaped.map(\.glyph))

        // The visual first letter has dx=-10. The other two add 20 and 10
        // to the chunk's width, which determines the middle and end anchors.
        let width = shaped.reduce(LayerTree.Float(30)) { $0 + $1.advance }
        #expect(chunk.shift.isApproximately(-fraction * width, tolerance: 0.001))
        var pen = LayerTree.Float(100)
        let offsets: [LayerTree.Float] = [10, 20, -10]
        for (glyph, reference) in zip(placed, shaped) {
            pen += offsets[reference.index]
            #expect(glyph.position.x.isApproximately(pen, tolerance: 0.001))
            pen += reference.advance
        }
    }

    @Test
    func rotatingAnArabicWordPreservesJoiningFormsAndUnrotatedAdvances() throws {
        let (builder, text, state) = try layout(
            """
            <text x="100" y="110" text-anchor="middle" rotate="45" font-family="Noto Sans" font-size="64">هالو</text>
            """
        )
        let chunk = try #require(builder.makeTextChunks(for: text, with: state).first)
        let placed = chunk.runs.compactMap(\.glyphs).flatMap { $0 }
        let shaped = Builder.makeShapedText("هالو", with: builder.makeTextAttributes(with: state))
        let glyphs = shaped.flatMap(\.glyphs)
        try #require(!glyphs.isEmpty)
        try #require(placed.map(\.glyph) == glyphs.map(\.glyph))
        #expect(placed.map(\.fontName) == shaped.flatMap { run in run.glyphs.map { _ in run.fontName } })
        #expect(chunk.runs.allSatisfy { $0.rotate.isApproximately(45, tolerance: 0.001) })
        let width = glyphs.reduce(LayerTree.Float.zero) { $0 + $1.advance }
        #expect(chunk.shift.isApproximately(-width / 2, tolerance: 0.001))
        for (glyph, reference) in zip(placed, glyphs) {
            #expect(glyph.position.x.isApproximately(100 + reference.x, tolerance: 0.001))
            #expect(glyph.position.y.isApproximately(110 - reference.y, tolerance: 0.001))
        }
    }

    @Test(arguments: [("ltr", "23 קחרמ km"), ("rtl", "km 23 קחרמ")] as [(String, String)])
    func mixedUnitsKeepDigitAndLetterOrderWhenSpaced(_ direction: String, _ expected: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="160" direction="\(direction)" letter-spacing="2">מרחק 23 km</text>
            """
        )
        let chunk = try #require(builder.makeTextChunks(for: text, with: state).first)
        #expect(chunk.runs.map(\.string).joined() == expected)
        #expect(chunk.anchor == (direction == "rtl" ? .end : .start))
    }

    @Test
    func mixedStyleParagraphsChargeEachFontChangeToTheWorkBudget() throws {
        let (builder, text, state) = try layout(
            """
            <text>מרחק <tspan font-weight="bold">23</tspan> km</text>
            """
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 767
        #expect(throws: SVG.LimitError(resource: .work, limit: 767)) {
            _ = try SVGExecution.run(limits: limits) {
                builder.makeShapedCharacters(for: items, paragraph: (.ltr, .normal)) { _, _ in }
            }
        }
    }

    @Test(
        arguments: [
            ("ltr", "23 קחרמ km"), ("rtl", "km 23 קחרמ"),
        ] as [(String, String)],
        [false, true]
    )
    func changingFontAndLanguageKeepsTheDistanceTogether(_ label: (String, String), _ path: Bool) throws {
        let (direction, expected) = label
        let (builder, text, state) = try layout(
            """
            <text x="150" direction="\(direction)"><tspan lang="he">מרחק</tspan> <tspan
              font-weight="bold" fill="red">23</tspan> <tspan lang="en">km</tspan></text>
            """
        )
        let chunks = builder.makeTextChunks(for: text, with: state, onPath: path)
        try #require(chunks.count == 1)
        let runs = chunks[0].runs
        #expect(runs.map(\.string).joined() == expected)
        #expect(runs.first { $0.string == "קחרמ" }?.state.language == "he")
        #expect(runs.first { $0.string == "km" }?.state.language == "en")
        let digits = try #require(runs.first { $0.string == "23" })
        #expect(digits.state.fontWeight == 700)
        #expect(digits.state.fill != state.fill)
        let glyphs = try #require(digits.glyphs)
        #expect(glyphs.count == 2)
        #expect(glyphs.allSatisfy { ($0.pathMidpoint != nil) == path })
    }

    @Test(arguments: ["font-weight='bold'", "font-size='36'", "lang='en'"])
    func arabicWordsKeepTheirOrderAcrossAnEmphasizedNumber(_ attributes: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="15">السعر <tspan \(attributes)>23</tspan> ريال</text>
            """
        )
        let runs = builder.makeTextChunks(for: text, with: state).flatMap(\.runs)
        #expect(runs.map(\.string).joined() == "لاير 23 رعسلا")
        let digits = try #require(runs.first { $0.string == "23" })
        let glyphs = try #require(digits.glyphs)
        try #require(glyphs.count == 2)
        #expect(glyphs[1].position.x > glyphs[0].position.x)
    }

    @Test(arguments: ["bidi-override", "isolate-override"])
    func inlineControlsLeaveTheOriginalPositionListsIntact(_ mode: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="50" rotate="1 2 3 4">A<tspan direction="rtl" unicode-bidi="\(mode)">B<tspan
               font-size="32">C</tspan></tspan>D</text>
            """
        )
        let runs = builder.makeTextChunks(for: text, with: state).flatMap(\.runs)
        #expect(runs.map(\.string) == ["A", "C", "B", "D"])
        #expect(runs.map(\.rotate) == [1, 3, 2, 4])
        #expect(runs.map(\.state.fontSize) == [22, 32, 22, 22])
        #expect(runs.allSatisfy { $0.glyphs?.count == 1 })
    }

    @Test
    func unpositionedLiteralOverrideRetainsTheNativeGlyphOrder() throws {
        let (builder, text, state) = try layout("<text>A&#x202E;BC&#x202C;D</text>")
        let run = try #require(builder.makeTextChunks(for: text, with: state).first?.runs.first)
        #expect(run.string == "ACBD")
        let glyphs = try #require(run.glyphs)
        let expected = Builder.makeShapedText("ACBD", with: builder.makeTextAttributes(with: state))
        #expect(glyphs.map(\.glyph) == expected.flatMap(\.glyphs).map(\.glyph))
    }

    @Test
    func absoluteCoordinatesReopenTheEnclosingOverrideOnTheNewLine() throws {
        let (builder, text, state) = try layout(
            """
            <text x="50" y="30">A<tspan direction="rtl" unicode-bidi="bidi-override">BC<tspan
              x="120" dy="35">DE</tspan></tspan>F</text>
            """
        )
        let chunks = builder.makeTextChunks(for: text, with: state)
        try #require(chunks.count == 2)
        #expect(chunks[0].runs.map(\.string).joined() == "ACB")
        #expect(chunks[1].runs.map(\.string).joined() == "EDF")
        #expect(chunks[1].runs.allSatisfy { $0.origin.y.isApproximately(65, tolerance: 0.001) })
    }

    @Test
    func zeroSizedSpansDoNotConsumeAVisiblePosition() throws {
        let (builder, text, state) = try layout(
            """
            <text x="40" rotate="10 15 20">א<tspan font-size="0">?</tspan>ב</text>
            """
        )
        let runs = builder.makeTextChunks(for: text, with: state).flatMap(\.runs)
        try #require(runs.count == 2)
        #expect(runs.map(\.string) == ["ב", "א"])
        #expect(runs[0].rotate.isApproximately(20, tolerance: 0.001))
        #expect(runs[1].rotate.isApproximately(10, tolerance: 0.001))
    }

    @Test
    func cursiveFormsSurviveAnInlinePaintChange() throws {
        let (builder, text, state) = try layout(
            """
            <text x="50"><tspan fill="green">مرح</tspan>با</text>
            """
        )
        let runs = builder.makeTextChunks(for: text, with: state).flatMap(\.runs)
        try #require(runs.count == 2)
        let reference = Builder.makeShapedText("مرحبا", with: builder.makeTextAttributes(with: state))
        let painted = runs.compactMap(\.glyphs).flatMap { $0 }.map(\.glyph)
        #expect(!painted.isEmpty)
        #expect(painted == reference.flatMap(\.glyphs).map(\.glyph))
        #expect(runs[0].string == "اب")
        #expect(runs[1].string == "حرم")
    }

    @Test
    func leadingLogicalAnchorBelongsToTheChunk() throws {
        let (builder, text, state) = try layout(
            """
            <text x="80" text-anchor="middle">א<tspan text-anchor="end">ב</tspan></text>
            """
        )
        let chunk = try #require(builder.makeTextChunks(for: text, with: state).first)
        #expect(chunk.runs.first?.string == "ב")
        #expect(chunk.anchor == .middle)
    }
    #endif
}
