// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeTextPositionIndexTests {

    private func parse(_ body: String) throws -> DOM.SVG {
        try DOM.SVG.parse(xml: #"<svg width="240" height="120">\#(body)</svg>"#)
    }

    private func collect(_ body: String) throws -> LayerTree.Builder.TextInput {
        let svg = try parse(body)
        let text = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        return builder.collectTextCharacters(for: text, with: builder.createState(for: text, inheriting: .init()))
    }

    @Test(
        arguments: [
            ("é", 1), ("e&#x301;", 2), ("&#x1F600;", 1), ("&#x2764;&#xFE0F;", 2),
            ("&#x1F469;&#x200D;&#x1F4BB;", 3), ("&#x1F3F3;&#xFE0F;&#x200D;&#x1F308;", 4),
        ] as [(String, Int)]
    )
    func positionsCountCodePointsWhileShapingKeepsTheCluster(_ cluster: String, _ count: Int) throws {
        let input = try collect(
            """
            <text x="10 20 30 40 50" y="1 2 3 4 5" rotate="0 5 10 15 20">\(cluster)B</text>
            """
        )
        let letters = input.characters
        try #require(letters.count == 2)
        #expect(letters[0].character.unicodeScalars.count == count)
        #expect(letters[1].character == "B")
        #expect(letters.map(\.x) == [10, Float(10 * (count + 1))])
        #expect(letters.map(\.y) == [1, Float(count + 1)])
        #expect(letters.map(\.rotate) == [0, Float(count * 5)])
    }

    @Test
    func unusedShiftsAccumulateOnceAndTheLastRotationRepeats() throws {
        let input = try collect(
            """
            <text dx="1 20 30 4" dy="5 -6 -7 -8" rotate="10 80 45">a&#x308;&#x323;BC</text>
            """
        )
        #expect(input.characters.map(\.dx) == [1, 54, 0])
        #expect(input.characters.map(\.dy) == [5, -21, 0])
        #expect(input.characters.map(\.rotate) == [10, 45, 45])
    }

    @Test
    func resolveNestedListsBeforeCarryingRelativeOffsetsAcrossTheSpanBoundary() throws {
        let input = try collect(
            """
            <text x="1 2 3 4 5" dx="1 2 3 4 5" dy="1 2 3 4 5" rotate="1 2 3 4 5">A<tspan
              textLength="40" x="80 81" dx="10 11" rotate="70 71"><tspan dy="9">e&#x301;</tspan>B</tspan>C</text>
            """
        )
        let letters = input.characters
        #expect(letters.map(\.x) == [1, 80, 4, 5])
        #expect(letters.map(\.dx) == [1, 10, 15, 5])
        #expect(letters.map(\.dy) == [1, 9, 7, 5])
        #expect(letters.map(\.rotate) == [1, 70, 71, 5])
        #expect(letters.map(\.singleDX) == [false, false, false, false])
        #expect(letters.map(\.singleDY) == [false, true, false, false])
        #expect(input.lengths.map(\.range) == [1..<3])
    }

    @Test
    func skippedControlsAndSuppressedSpansDoNotConsumePositions() throws {
        let input = try collect(
            """
            <text x="1 2 3 4 5">&#x2067;e&#x301;&#x2069;&#xAD;<tspan
              display="none">e&#x301;</tspan><tspan visibility="hidden">e&#x301;</tspan>B</text>
            """
        )
        #expect(input.characters.map(\.x) == [1, 3, 5])
    }

    @Test
    func aSectionKeepsPendingShiftsAndTheOriginalListLengths() throws {
        let svg = try parse(
            """
            <text x="1 2 3" dx="4 5 6" dy="7 8" rotate="10 20">e&#x301;<textPath
              path="M0 30H150"><tspan display="none">X</tspan></textPath><tspan dy="9">B</tspan>C</text>
            """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        let cursor = LayerTree.Builder.TextPositionCursor(text)
        let letters = text.sections.flatMap { section in
            builder.collectTextCharacters(for: DOM.Text(runs: section.runs), with: .init(), cursor: cursor).characters
        }
        #expect(letters.map(\.x) == [1, 3, nil])
        #expect(letters.map(\.dx) == [4, 11, 0])
        #expect(letters.map(\.dy) == [7, 17, 0])
        #expect(letters.map(\.singleDX) == [false, false, false])
        #expect(letters.map(\.singleDY) == [false, true, false])
        #expect(letters.map(\.rotate) == [10, 20, 20])
    }

    @Test
    func nestedRotationsShareThePositioningBudget() throws {
        let label = String(repeating: "z", count: 256)
        let svg = try parse(
            """
            <text rotate="5"><tspan rotate="10"><tspan rotate="20">\(label)</tspan></tspan></text>
            """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        var limits = SVG.Limits.untrusted
        // Enough for the characters and two positioning passes.
        limits.maxWork = (64 + 2) * label.count
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            _ = try SVGExecution.run(limits: limits) { builder.makeTextCharacters(for: text, with: .init()) }
        }
    }

    #if canImport(CoreText)
    @Test(arguments: [(0, 0), (2, -5)] as [(Int, Int)])
    func straightTextContinuesAfterEveryCodePointOnThePath(_ dx: Int, _ dy: Int) throws {
        let svg = try parse(
            """
            <text x="8 12 90" y="2 4 40" dx="3 \(dx) 7" dy="1 \(dy) 6"><textPath
              path="M0 30H150">e&#x301;</textPath>After</text>
            """
        )
        func after(in layer: LayerTree.Layer) -> LayerTree.Point? {
            for item in layer.contents {
                switch item {
                case .text("After", let position, _): return position
                case .layer(let child):
                    if let point = after(in: child) { return point }
                default: break
                }
            }
            return nil
        }
        #expect(after(in: LayerTree.Builder(svg: svg).makeLayer()) == LayerTree.Point(97 + dx, 46 + dy))
    }
    #endif
}
