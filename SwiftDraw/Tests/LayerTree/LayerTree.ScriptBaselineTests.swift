// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
@testable import SwiftDraw
import Testing

struct LayerTreeScriptBaselineTests {
    private func document(_ body: String) throws -> DOM.SVG {
        #if canImport(CoreText)
        // Silkscreen has 1,000 units per em, with OS/2 offsets of 450 up and 140 down.
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
        let style = """
            <style>
              @font-face { font-family: Fixture; src: url(data:font/ttf;base64,\(data.base64EncodedString())); }
            </style>
            """
        #else
        let style = ""
        #endif
        return try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="480" height="200" font-size="100" font-family="Fixture">
                  \(style)
                  \(body)
                </svg>
                """
        )
    }

    private func baselines(in layer: LayerTree.Layer) -> [LayerTree.Float] {
        layer.contents.flatMap { item -> [LayerTree.Float] in
            switch item {
            case .text(_, let point, _): [point.y]
            case .layer(let child): baselines(in: child)
            default: []
            }
        }
    }

    @Test(arguments: ["sub", "super"])
    func aSmallerSpanAndItsRestyledChildShareTheParentOffset(_ shift: String) throws {
        let svg = try document(
            """
            <text x="10" y="100"><tspan font-size="50" baseline-shift="\(shift)">A<tspan
              font-family="sans-serif" font-size="25">B</tspan></tspan>C</text>
            """
        )
        let values = baselines(in: LayerTree.Builder(svg: svg).makeLayer())
        try #require(values.count == 3)
        #if canImport(CoreText)
        let expected: Float = shift == "sub" ? 114 : 55
        #else
        let expected: Float = shift == "sub" ? 120 : 100 - 100 / 3
        #endif
        #expect(values[0].isApproximately(expected, tolerance: 0.001))
        #expect(values[1].isApproximately(expected, tolerance: 0.001))
        #expect(values[2] == 100)
    }

    @Test
    func aZeroSizeParentHasNoScriptOffset() throws {
        let svg = try document(
            #"<text y="100" font-size="0"><tspan font-size="20" baseline-shift="super">A</tspan></text>"#
        )
        #expect(baselines(in: LayerTree.Builder(svg: svg).makeLayer()) == [100])
    }

    #if canImport(CoreText)
    @Test
    func overflowingTheShiftedBaselineRejectsTheLabelBeforePainting() throws {
        let svg = try document(
            #"<text y="-3e38" font-size="3e38"><tspan font-size="20" baseline-shift="super">H</tspan></text>"#
        )
        let builder = LayerTree.Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        let text = try #require(svg.childElements.first as? DOM.Text)
        let state = builder.createState(for: text, inheriting: root)
        #expect(builder.makeTextChunks(for: text, with: state).isEmpty)
    }

    @Test
    func unusedFallbackFontDoesNotSpendTheDecodingBudget() throws {
        let svg = try document(
            """
            <text font-family="Helvetica, Fixture"><tspan font-family="Helvetica"
              baseline-shift="super">A</tspan></text>
            """
        )
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        let layer = try SVGExecution.run(limits: limits) { LayerTree.Builder(svg: svg).makeLayer() }
        let values = baselines(in: layer)
        try #require(values.count == 1)
        #expect(values[0] < 0)
    }

    @Test
    func missingFamilyAdvancesToAnAvailableParentFace() throws {
        let svg = try document(
            """
            <text y="100" font-family="EntirelyAbsentFamily,Fixture"><tspan
              font-family="Helvetica" font-size="20" baseline-shift="super">A</tspan></text>
            """
        )
        let values = baselines(in: LayerTree.Builder(svg: svg).makeLayer())
        try #require(values.count == 1)
        #expect(values[0].isApproximately(55, tolerance: 0.001))
    }

    @Test
    func nestedShiftsUseTheirOwnParentAndKeepExplicitLengths() throws {
        let svg = try document(
            """
            <text y="100"><tspan font-size="50" baseline-shift="super">A<tspan
              font-size="25" baseline-shift="inherit">B</tspan><tspan
              font-size="25" baseline-shift="sub">C</tspan><tspan
              font-size="20" baseline-shift="0.5em">D</tspan>E</tspan>F</text>
            """
        )
        let values = baselines(in: LayerTree.Builder(svg: svg).makeLayer())
        // The outer 45-unit rise stays fixed. Two further shifts use the 50-unit face.
        let expected: [Float] = [55, 32.5, 62, 45, 55, 100]
        try #require(values.count == expected.count)
        for (actual, control) in zip(values, expected) {
            #expect(actual.isApproximately(control, tolerance: 0.001))
        }
    }

    @Test
    func shiftedPathInkDecorationAndCellsAgreeWithAnExplicitBaseline() throws {
        func outlines(in layer: LayerTree.Layer) -> [LayerTree.Rect] {
            layer.contents.flatMap { item -> [LayerTree.Rect] in
                switch item {
                case .shape(.path(let path), _, _): [path.bounds]
                case .layer(let child): outlines(in: child)
                default: []
                }
            }
        }
        func boxes(y: Int, shift: String) throws -> [LayerTree.Rect] {
            let svg = try document(
                """
                <text><textPath path="M10 \(y) H460" font-size="40" baseline-shift="\(shift)"
                  text-decoration="underline"><tspan font-family="sans-serif">H</tspan></textPath></text>
                """
            )
            let builder = LayerTree.Builder(svg: svg)
            let root = builder.createState(for: svg, inheriting: .init())
            let text = try #require(svg.childElements.first as? DOM.Text)
            let state = builder.createState(for: text, inheriting: root)
            let cells = try #require(builder.makeTextBounds(for: text, with: state))
            let paths = outlines(in: builder.makeLayer())
            try #require(paths.count == 2)
            return paths + [cells]
        }
        let actual = try boxes(y: 100, shift: "super")
        let control = try boxes(y: 55, shift: "0")
        for (a, b) in zip(actual, control) {
            #expect(a.minX.isApproximately(b.minX, tolerance: 0.001))
            #expect(a.minY.isApproximately(b.minY, tolerance: 0.001))
            #expect(a.width.isApproximately(b.width, tolerance: 0.001))
            #expect(a.height.isApproximately(b.height, tolerance: 0.001))
        }
    }

    @Test
    func parentMetricLookupsConsumeWorkEvenWithoutShaping() throws {
        let builder = LayerTree.Builder(svg: DOM.SVG(width: 1, height: 1))
        let parent = LayerTree.Builder.State()
        var limits = SVG.Limits.untrusted
        limits.maxWork = 128
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            _ = try SVGExecution.run(limits: limits) { builder.resolveScriptShift(.super, inheriting: parent) }
        }
    }
    #endif
}
