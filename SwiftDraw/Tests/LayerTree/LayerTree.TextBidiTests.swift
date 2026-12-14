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

    #if canImport(CoreText)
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
