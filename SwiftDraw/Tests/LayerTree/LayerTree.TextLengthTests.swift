//
//  LayerTree.TextLengthTests.swift
//  SwiftDraw
//
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.

import Foundation
import SwiftDrawDOM
@testable import SwiftDraw
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// SVG 2 `textLength` and `lengthAdjust`. The fitting is plain arithmetic over the characters'
/// advances, so it is tested with given advances on every platform.
struct LayerTreeTextLengthTests {

    private func parse(_ text: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" font-family="Helvetica" font-size="20">\(text)</svg>
                """
        )
    }

    private func characters(
        _ text: String
    ) throws -> ([LayerTree.Builder.TextCharacter], [LayerTree.Builder.TextLength]) {
        let svg = try parse(text)
        let element = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        let state = builder.createState(for: element, inheriting: .init())
        return (
            builder.makeTextCharacters(for: element, with: state), builder.makeTextLengths(for: element, with: state)
        )
    }

    /// The spacing after each character and the scale of each, with every advance 10
    private func fit(
        _ text: String,
        spacing: LayerTree.Float = 0
    ) throws -> (spacings: [LayerTree.Float], scales: [LayerTree.Float]) {
        let (characters, lengths) = try characters(text)
        return LayerTree.Builder.makeFittedSpacing(
            lengths,
            characters: characters,
            isDrawn: characters.map { _ in true },
            advances: characters.map { _ in 10 },
            spacings: characters.map { _ in spacing }
        )
    }

    // MARK: - parsing

    @Test(
        arguments: [
            (#"textLength="150""#, 150 as DOM.Coordinate?, nil as DOM.LengthAdjust?),
            (#"textLength="1in" lengthAdjust="spacingAndGlyphs""#, 96, .spacingAndGlyphs),
            (#"textLength="50%" lengthAdjust="spacing""#, 100, .spacing),
            (#"textLength="0""#, 0, nil),
            // negative and invalid lengths are ignored
            (#"textLength="-50""#, nil, nil),
            (#"textLength="inherit""#, nil, nil),
            (#"lengthAdjust="squash""#, nil, nil),
        ] as [(String, DOM.Coordinate?, DOM.LengthAdjust?)]
    )
    func textLengthIsParsed(attributes: String, length: DOM.Coordinate?, adjust: DOM.LengthAdjust?) throws {
        let svg = try parse(#"<text \#(attributes)>A<tspan \#(attributes)>B</tspan></text>"#)
        let text = try #require(svg.childElements.first as? DOM.Text)
        #expect(text.textLength == length)
        #expect(text.lengthAdjust == adjust)
        guard case .span(let span) = text.runs[1] else {
            Issue.record("expected a tspan")
            return
        }
        #expect(span.textLength == length)
        #expect(span.lengthAdjust == adjust)
    }

    @Test
    func lengthsAreListedInnermostFirst() throws {
        let (_, lengths) = try characters(#"<text textLength="100">A<tspan textLength="30">BC</tspan>D</text>"#)
        #expect(
            lengths == [
                .init(range: 1..<3, length: 30, adjust: .spacing),
                .init(range: 0..<4, length: 100, adjust: .spacing),
            ]
        )
    }

    // MARK: - fitting

    @Test
    func spacingSpreadsTheDifferenceBetweenTheCharacters() throws {
        // 4 characters of 10 fitted to 70: 30 more over 3 gaps (and after the last, as resvg)
        let fitted = try fit(#"<text textLength="70">ABCD</text>"#)
        #expect(fitted.spacings == [10, 10, 10, 10])
        #expect(fitted.scales == [1, 1, 1, 1])
    }

    @Test
    func spacingCountsTheExistingSpacing() throws {
        // natural: 4 × 10 + 3 × 2 = 46; fitted to 40: 6 less over 3 gaps
        let fitted = try fit(#"<text textLength="40">ABCD</text>"#, spacing: 2)
        #expect(fitted.spacings == [0, 0, 0, 0])
    }

    @Test
    func spacingAndGlyphsScalesTheCharactersAndTheirGaps() throws {
        // natural: 4 × 10 + 3 × 2 = 46; fitted to 92: everything twice as wide
        let fitted = try fit(#"<text textLength="92" lengthAdjust="spacingAndGlyphs">ABCD</text>"#, spacing: 2)
        #expect(fitted.scales == [2, 2, 2, 2])
        // the spacing between the characters doubles; after the last it stays
        #expect(fitted.spacings == [4, 4, 4, 2])
    }

    // SwiftDraw fork change. Nested lengths reserve their own advances.
    @Test(arguments: ["spacing", "spacingAndGlyphs"], ["spacing", "spacingAndGlyphs"])
    func parentFitsAroundAResolvedSpan(_ outer: String, _ inner: String) throws {
        let child = #"<tspan textLength="30" lengthAdjust="\#(inner)">BC</tspan>"#
        let fitted = try fit(#"<text textLength="100" lengthAdjust="\#(outer)">A\#(child)D</text>"#)
        var pen: LayerTree.Float = 0
        var starts = [LayerTree.Float]()
        for i in fitted.scales.indices {
            starts.append(pen)
            pen += 10 * fitted.scales[i] + fitted.spacings[i]
        }
        let expected: [LayerTree.Float] = [0, 35, inner == "spacing" ? 55 : 50, outer == "spacing" ? 90 : 65]
        try #require(starts == expected)
        #expect((starts[2] + 10 * fitted.scales[2] - starts[1]).isApproximately(30, tolerance: 0.001))
        #expect((starts[3] + 10 * fitted.scales[3]).isApproximately(100, tolerance: 0.001))
    }

    @Test
    func scalingUsesOnlyTheOriginalOuterGapsIncludingRelativeMoves() throws {
        let fitted = try fit(
            """
            <text textLength="90" lengthAdjust="spacingAndGlyphs"
                  dx="0 4 6 2">A<tspan textLength="30">BC</tspan>D</text>
            """,
            spacing: 2
        )
        // The 30 units around BC (two advances and gaps of 6 and 4) double.
        #expect(fitted.scales == [2, 1, 1, 2])
        #expect(fitted.spacings == [8, 4, 6, 2])
    }

    @Test
    func threeLevelsOfFittingKeepIndependentGaps() throws {
        let fitted = try fit(
            #"<text textLength="160">A<tspan textLength="80">B<tspan textLength="30">CD</tspan>E</tspan>F</text>"#
        )
        #expect(fitted.spacings == [30, 15, 10, 15, 30, 30])
    }

    @Test(arguments: [60, 100])
    func fixedSiblingsCanOnlyChangeTheirSharedGap(_ width: Int) throws {
        let left = #"<tspan textLength="30">AB</tspan>"#
        let right = #"<tspan textLength="40" lengthAdjust="spacingAndGlyphs">CD</tspan>"#
        let fitted = try fit(
            #"<text textLength="\#(width)" lengthAdjust="spacingAndGlyphs">\#(left)\#(right)</text>"#
        )
        #expect(fitted.scales == [1, 1, 2, 2])
        #expect(fitted.spacings == [10, LayerTree.Float(width - 70), 0, 0])
    }

    @Test
    func aSingleLetterWithNoGapReservesOnlyItsActualAdvance() throws {
        let fitted = try fit(
            #"<text textLength="50" lengthAdjust="spacingAndGlyphs">A<tspan textLength="30">B</tspan>C</text>"#
        )
        #expect(fitted.scales == [2, 1, 2])
    }

    @Test
    func aSoleFittedChildKeepsItsAdvanceAndTrailingGap() throws {
        let fitted = try fit(
            #"<text textLength="50" lengthAdjust="spacingAndGlyphs"><tspan textLength="30">AB</tspan></text>"#
        )
        #expect(fitted.scales == [1, 1])
        #expect(fitted.spacings == [10, 10])
    }

    @Test
    func nestedGapsUseVisualEdgesAndSkipUndrawnCharacters() throws {
        let (input, lengths) = try characters(
            #"<text textLength="100">A<tspan textLength="30">B<tspan font-size="0">X</tspan>C</tspan>D</text>"#
        )
        try #require(input.count == 5)
        var items = input
        let spacings = Array(repeating: LayerTree.Float(0), count: items.count)
        let order = LayerTree.Builder.TextVisualOrder(
            groups: [(start: 0, order: [3, 2, 1, 0])],
            characters: &items,
            drawnIndices: [0, 1, 3, 4],
            spacings: spacings,
            projectedOrFitted: true
        )
        let fitted = LayerTree.Builder.makeFittedSpacing(
            lengths,
            characters: items,
            isDrawn: items.map { $0.state.fontSize > 0 },
            advances: items.map { _ in 10 },
            spacings: spacings,
            visualOrder: order
        )
        // Visual order is DCBA. C owns the inner gap and B owns the gap before A.
        #expect(fitted.spacings == [25, 25, 0, 10, 25])
    }

    @Test
    func aChildTakingAllTheAvailableWidthPreservesTheOtherGlyphs() throws {
        let fitted = try fit(
            #"<text textLength="40" lengthAdjust="spacingAndGlyphs">😀<tspan textLength="40">BC</tspan>D</text>"#
        )
        #expect(fitted.scales == [1, 1, 1, 1])
        #expect(fitted.spacings == [-10, 20, -10, 0])
    }

    @Test(arguments: ["spacing", "spacingAndGlyphs"])
    func aVisuallySplitChildExcludesParentGapsFromItsInterior(_ adjust: String) throws {
        let (input, lengths) = try characters(
            #"<text textLength="100" lengthAdjust="\#(adjust)">A<tspan textLength="30">Bא</tspan>בC</text>"#
        )
        try #require(input.count == 5)
        var items = input
        let spacings = items.map { _ in LayerTree.Float(0) }
        let order = LayerTree.Builder.TextVisualOrder(
            groups: [(start: 0, order: [0, 1, 3, 2, 4])],
            characters: &items,
            drawnIndices: nil,
            spacings: spacings,
            projectedOrFitted: true
        )
        let fitted = LayerTree.Builder.makeFittedSpacing(
            lengths,
            characters: items,
            isDrawn: items.map { _ in true },
            advances: items.map { _ in 10 },
            spacings: spacings,
            visualOrder: order
        )
        // Bet falls between B and Alef. Keep the 30-unit child and Bet's advance
        // together, then allocate 60 units to the two outside letters and gaps.
        let scaled = adjust == "spacingAndGlyphs"
        #expect(fitted.scales == (scaled ? [3, 1, 1, 1, 3] : [1, 1, 1, 1, 1]))
        #expect(fitted.spacings == (scaled ? [0, 10, 0, 0, 0] : [20, 10, 20, 0, 20]))
    }

    @Test
    func interleavedSiblingsKeepTheirOwnGapsAndRelativeMoves() throws {
        let (input, lengths) = try characters(
            """
            <text textLength="140" dx="0 2 4 6 8 10">A<tspan textLength="30">Bא</tspan><tspan
                textLength="40">בC</tspan>D</text>
            """
        )
        try #require(input.count == 6)
        var items = input
        let spacings = items.map { _ in LayerTree.Float(1) }
        let order = LayerTree.Builder.TextVisualOrder(
            groups: [(start: 0, order: [0, 1, 3, 2, 4, 5])],
            characters: &items,
            drawnIndices: nil,
            spacings: spacings,
            projectedOrFitted: true
        )
        let fitted = LayerTree.Builder.makeFittedSpacing(
            lengths,
            characters: items,
            isDrawn: items.map { _ in true },
            advances: items.map { _ in 10 },
            spacings: spacings,
            visualOrder: order
        )
        // The interleaved block measures 30 + 40 plus 1 after Alef and 6 before Bet.
        // The two outside gaps split the remaining 29 after advances and dx.
        #expect(fitted.spacings == [15.5, 6, 1, 12, 15.5, 15.5])
    }

    @Test
    func absolutePositionsSplitTheAncestorIntoIndependentChunks() throws {
        let fitted = try fit(
            #"<text textLength="500"><tspan x="20" textLength="50">ABC</tspan><tspan x="20" y="40" textLength="20">DE</tspan></text>"#
        )
        // ABC: 30 fitted to 50; DE: 20 fitted to 20; the text's own length is not applied
        #expect(fitted.spacings == [10, 10, 10, 0, 0])
    }

    @Test
    func aSingleCharacterHasNoSpacingToChange() throws {
        #expect(try fit(#"<text textLength="70">A</text>"#).spacings == [0])
        #expect(try fit(#"<text textLength="20" lengthAdjust="spacingAndGlyphs">A</text>"#).scales == [2])
    }

    @Test
    func anElementSpanningChunksIsNotFitted() throws {
        #expect(try fit(#"<text textLength="100" x="0 50">AB</text>"#).spacings == [0, 0])
    }

    // MARK: - layout

    @Test
    func theTextAfterAFittedSpanMovesOn() throws {
        let svg = try parse(#"<text x="10">A<tspan textLength="80">BC</tspan>D</text>"#)
        let element = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        let state = builder.createState(for: element, inheriting: builder.createState(for: svg, inheriting: .init()))
        let runs = builder.makeTextChunks(for: element, with: state).flatMap(\.runs)
        try #require(runs.count == 3)
        // the span spans 80 between the start of B and the end of C
        #expect(abs(runs[1].advance - 80) < 0.01)
        #expect(runs[1].glyphs != nil)
        #expect(runs[2].origin.x > runs[1].origin.x + 80)
    }

    #if canImport(CoreText)
    @Test(arguments: ["spacing", "spacingAndGlyphs"], [false, true])
    func middleAnchoredBoundsIncludeTheFittedOuterWidth(_ adjust: String, path: Bool) throws {
        let label = #"H<tspan textLength="40" lengthAdjust="spacingAndGlyphs">HH</tspan>H"#
        let fit = #"textLength="120" lengthAdjust="\#(adjust)""#
        let guide = #"path="M0 100H200" startOffset="100""#
        let body =
            path
            ? #"<text text-anchor="middle"><textPath \#(guide) \#(fit)>\#(label)</textPath></text>"#
            : #"<text x="100" y="100" text-anchor="middle" \#(fit)>\#(label)</text>"#
        let svg = try parse(body)
        let element = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        let state = builder.createState(for: element, inheriting: builder.createState(for: svg, inheriting: .init()))
        let bounds = try #require(builder.makeTextBounds(for: element, with: state))
        #expect(bounds.x.isApproximately(40, tolerance: 0.001))
        #expect(bounds.width.isApproximately(120, tolerance: 0.001))
    }

    @Test
    func spacingAndGlyphsStretchesTheGlyphRun() throws {
        let layer = LayerTree.Builder(
            svg: try parse(#"<text x="10" y="50" textLength="150" lengthAdjust="spacingAndGlyphs">AB</text>"#)
        ).makeLayer()
        func runs(_ layer: LayerTree.Layer) -> [LayerTree.GlyphRun] {
            layer.contents.flatMap { contents -> [LayerTree.GlyphRun] in
                switch contents {
                case .glyphs(let run): [run]
                case .layer(let child): runs(child)
                default: []
                }
            }
        }
        let run = try #require(runs(layer).first)
        let natural = LayerTree.Builder.makeAdvance(for: "AB", with: run.attributes)
        #expect(abs(run.scaleX - 150 / natural) < 0.001)
        let path = try #require(CGProvider.createGlyphPath(from: run))
        #expect(path.boundingBoxOfPath.width > 120)
    }
    #endif
}
