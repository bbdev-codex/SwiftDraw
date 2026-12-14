// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeVerticalTextTests {
    @Test(
        arguments: [
            ("A", false), ("3", false), ("ب", false), ("a\u{301}", false), ("漢", true),
            ("한", true), ("「", true), ("あ", true), ("。", true), ("ー", true),
            ("😀", true), ("👨‍👩‍👦", true),
        ] as [(Character, Bool)]
    )
    func verticalOrientationOfTheWholeCluster(_ character: Character, _ upright: Bool) {
        #expect(Builder.GlyphFlow(character, orientation: .mixed) == (upright ? .vertical : .horizontal))
        #expect(Builder.GlyphFlow(character, orientation: .upright) == (upright ? .vertical : .uprightHorizontal))
        #expect(Builder.GlyphFlow(character, orientation: .sideways) == .horizontal)
    }

    private typealias Builder = LayerTree.Builder

    @Test
    func synthesizedVerticalAdvancesKeepCombiningMarksInTheSameCell() throws {
        let run = Builder.ShapedRun(
            fontName: "Example",
            glyphs: [
                .init(glyph: 1, x: 0, advance: 20, index: 0, uprightOrigin: .init(15, 8)),
                .init(glyph: 2, x: 0, advance: 0, index: 1, uprightOrigin: .init(12, 4)),
                .init(glyph: 3, x: 20, advance: 20, index: 2, uprightOrigin: .init(15, 10)),
            ],
            synthesizedVerticalMetrics: .init(ascent: 18, advance: 24)
        )
        let cells = Builder.makeShapedCharacters([run], for: "x\u{301}あ")
        try #require(cells.count == 2)
        #expect(cells[0].advance.isApproximately(24, tolerance: 0.001))
        #expect(cells[1].advance.isApproximately(24, tolerance: 0.001))
        #expect(cells[0].glyphs.map(\.uprightOrigin) == [.init(18, 8), .init(15, 4)])
        #expect(cells[1].glyphs.first?.uprightOrigin == .init(18, 10))
    }

    private func layout(_ text: String) throws -> (Builder, DOM.Text, Builder.State) {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="240" height="240" font-family="Helvetica" font-size="20">
                  \(text)
                </svg>
                """
        )
        let element = try #require(svg.childElements.first as? DOM.Text)
        let builder = Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        return (builder, element, builder.createState(for: element, inheriting: root))
    }

    @Test(arguments: ["tb", "tb-rl", "vertical-rl", "vertical-lr"])
    func absoluteAndRelativeCoordinatesFollowThePhysicalAxes(_ mode: String) throws {
        let (builder, text, state) = try layout(
            #"<text x="30" y="40" dx="2" dy="3" writing-mode="\#(mode)">HH</text>"#
        )
        let chunks = builder.makeTextChunks(for: text, with: state)
        let run = try #require(chunks.first?.runs.first)
        #expect(run.origin.x.isApproximately(43, tolerance: 0.001))
        #expect(run.origin.y.isApproximately(-32, tolerance: 0.001))
    }

    #if canImport(CoreText)
    @Test
    func orientationChangesChargeOnlyDistinctSingleScalarShapesInAStyle() throws {
        let (builder, text, state) = try layout(
            #"<text writing-mode="vertical-rl">A本A本A本A本</text>"#
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 512
        let shaped = try SVGExecution.run(limits: limits) { builder.makeShapedCharacters(for: items) }
        try #require(shaped.count == 8)
        #expect(Array(shaped.prefix(2)) == Array(shaped.suffix(2)))
        #expect(shaped[0].glyphs.first?.uprightOrigin == nil)
        #expect(shaped[1].glyphs.first?.uprightOrigin != nil)
        limits.maxWork = 511
        #expect(throws: SVG.LimitError(resource: .work, limit: 511)) {
            _ = try SVGExecution.run(limits: limits) { builder.makeShapedCharacters(for: items) }
        }
    }

    @Test
    func positionedSingleScalarsRespectFontSizeChanges() throws {
        let (builder, text, state) = try layout(
            #"<text x="20 40 60">H<tspan font-size="40">H</tspan>H</text>"#
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        let shaped = builder.makeShapedCharacters(for: items)
        try #require(shaped.count == 3)
        #expect(items.map(\.state.fontSize) == [20, 40, 20])
        #expect(shaped[0] == shaped[2])
        #expect(shaped[1].advance.isApproximately(2 * shaped[0].advance, tolerance: 0.001))
    }

    @Test(arguments: ["Hi", "אב", "بب"])
    func forcedUprightPreservesLogicalOrderAndIsolatedHorizontalForms(_ letters: String) throws {
        let (builder, text, state) = try layout(
            """
            <text x="60" y="20" font-family="Hiragino Sans, Helvetica" direction="rtl"
                  writing-mode="vertical-rl" style="text-orientation:upright">\(letters)</text>
            """
        )
        let chunks = builder.makeTextChunks(for: text, with: state)
        let first = try #require(chunks.first)
        let glyphs = first.runs.flatMap { $0.glyphs ?? [] }
        let attributes = builder.makeTextAttributes(with: state)
        let isolated = letters.flatMap {
            Builder.makeShapedText(String($0), with: attributes, ligatures: false, kerning: false)
        }
        #expect(first.anchor == .start)
        #expect(glyphs.map(\.glyph) == isolated.flatMap(\.glyphs).map(\.glyph))
        try #require(glyphs.count == 2)
        #expect(glyphs[0].position.x < glyphs[1].position.x)
        #expect(glyphs.allSatisfy { $0.uprightOrigin != nil })
    }

    @Test
    func horizontalCombiningMarkKeepsItsAttachmentWhenTurnedUpright() throws {
        let (builder, _, state) = try layout(#"<text x="60" y="20">x</text>"#)
        var cells: [Builder.ShapedCharacter] = [
            .init(
                advance: 14,
                glyphs: [
                    .init(fontName: "Helvetica", glyph: 1, offset: .zero),
                    .init(fontName: "Helvetica", glyph: 2, offset: .init(3, -4)),
                ]
            )
        ]
        Builder.orientHorizontalClustersUpright(&cells, with: builder.makeTextAttributes(with: state))
        let first = try #require(cells[0].glyphs[0].uprightOrigin)
        let mark = try #require(cells[0].glyphs[1].uprightOrigin)
        #expect((first.x - mark.x).isApproximately(4, tolerance: 0.001))
        #expect((first.y - mark.y).isApproximately(3, tolerance: 0.001))
        #expect(cells[0].glyphs.allSatisfy { $0.offset == .zero })
    }

    @Test
    func inheritedModeUsesVerticalFormsAndRespectsInlineOrientation() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="140" height="180" writing-mode="vertical-rl">
                  <text x="50" y="25">A日<tspan text-orientation="upright">B</tspan><tspan text-orientation="sideways">本</tspan></text>
                </svg>
                """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let builder = Builder(svg: svg)
        let state = builder.createState(for: text, inheriting: builder.createState(for: svg, inheriting: .init()))
        let chunks = builder.makeTextChunks(for: text, with: state)
        let glyphs = chunks.flatMap(\.runs).flatMap { $0.glyphs ?? [] }
        #expect(glyphs.map { $0.uprightOrigin != nil } == [false, true, true, false])
    }

    @Test(
        arguments: [
            ("start", "ltr", 100), ("middle", "ltr", 60), ("end", "ltr", 20),
            ("start", "rtl", 20), ("end", "rtl", 100),
        ] as [(String, String, LayerTree.Float)]
    )
    func fittedColumnAnchorsUseItsHeight(_ anchor: String, _ direction: String, _ minY: LayerTree.Float) throws {
        let (builder, text, state) = try layout(
            """
            <text x="80" y="100" writing-mode="vertical-lr" text-anchor="\(anchor)" direction="\(direction)"
                  textLength="80" lengthAdjust="spacingAndGlyphs">ABC</text>
            """
        )
        let bounds = try #require(builder.makeTextBounds(for: text, with: state))
        #expect(bounds.height.isApproximately(80, tolerance: 0.001))
        #expect(bounds.minY.isApproximately(minY, tolerance: 0.001))
        #expect(bounds.minX < 80 && bounds.maxX > 80)
        #expect(bounds.width < 40)
    }

    @Test(
        arguments: [
            ("mixed", false), ("sideways", false), ("upright", true),
        ] as [(String, Bool)]
    )
    func columnOrientationTurnsTheInkAsWellAsItsAdvance(_ orientation: String, _ upright: Bool) throws {
        let (builder, text, state) = try layout(
            """
            <text x="80" y="60" writing-mode="vertical-rl" text-orientation="\(orientation)">I</text>
            """
        )
        let contents = try #require(builder.makeTextContents(from: text, with: state))
        guard case .layer(let layer) = contents, case .shape(let shape, _, _) = try #require(layer.contents.first)
        else {
            Issue.record("Expected a projected glyph outline")
            return
        }
        let box = try #require(shape.bounds)
        if upright {
            #expect(box.height > box.width * 2)
        } else {
            #expect(box.width > box.height * 2)
        }
        #expect(box.minX < 80 && box.maxX > 80)
        #expect(box.minY >= 60 && box.maxY < 90)
    }

    @Test
    func verticalPathOffsetsUseYAndIgnoreX() throws {
        let (builder, text, state) = try layout(
            #"<text x="195" y="12" dx="4" dy="5" writing-mode="vertical-rl">日本</text>"#
        )
        let chunks = builder.makeTextChunks(for: text, with: state, onPath: true)
        let run = try #require(chunks.first?.runs.first)
        #expect(run.origin.x.isApproximately(17, tolerance: 0.001))
        #expect(run.origin.y.isApproximately(-4, tolerance: 0.001))
        let glyph = try #require(run.glyphs?.first)
        #expect(glyph.uprightOrigin != nil)
        let midpoint = try #require(glyph.pathMidpoint)
        #expect(midpoint > 17)
    }
    #endif
}
