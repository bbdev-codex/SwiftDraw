// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDraw
import SwiftDrawDOM
import Testing

struct LayerTreeLineHeightTests {
    private typealias Command = RendererCommand<LayerTreeProvider.Types>

    private func parse(_ body: String) throws -> DOM.SVG {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="240" height="120" font-size="16" style="line-height:1.25">
              \(body)
            </svg>
            """
        return try DOM.SVG.parse(data: Data(xml.utf8))
    }

    private func commands(_ body: String) throws -> [Command] {
        let layer = LayerTree.Builder(svg: try parse(body)).makeLayer()
        let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        return generator.renderCommands(for: layer, colorConverter: .default)
    }

    private func widths(_ commands: [Command]) -> [Float] {
        commands.compactMap {
            if case .setLine(width: let width) = $0 { return width }
            return nil
        }
    }

    @Test(arguments: [("2", Float(24)), ("200%", 40), ("2em", 40)])
    func aNumberTracksTheNewFontSizeWhileLengthsAreComputedOnTheParent(
        _ height: String,
        _ childLine: Float
    ) throws {
        let result = try commands(
            """
            <style>.mark { line-height: \(height); stroke-dasharray: .25lh .75rlh }</style>
            <g class="mark" font-size="20" stroke="blue">
              <path font-size="12" stroke-width=".5lh" d="M10 40H200"/>
            </g>
            """
        )
        let width = try #require(widths(result).first)
        #expect(width.isApproximately(childLine / 2, tolerance: 0.001))
        let dashes = result.compactMap { command -> [Float]? in
            if case .setLineDash(_, let lengths) = command, !lengths.isEmpty { return lengths }
            return nil
        }
        // All three declarations produce 40px on the group. Its dash lengths are already absolute.
        try #require(dashes.count == 1)
        let lengths = dashes[0]
        try #require(lengths.count == 2)
        #expect(lengths[0].isApproximately(10, tolerance: 0.001))
        #expect(lengths[1].isApproximately(15, tolerance: 0.001))
    }

    @Test
    func eachUseResolvesTheStrokeOfTheReferencedPath() throws {
        let result = try commands(
            """
            <defs style="line-height:90px">
              <path id="p" d="M10 20H200" stroke="blue" stroke-width=".25lh"/>
            </defs>
            <use href="#p" style="line-height:2"/>
            <use href="#p" y="30" font-size="20" style="line-height:1.5"/>
            """
        )
        let values = widths(result)
        try #require(values.count == 2)
        #expect(values[0].isApproximately(8, tolerance: 0.001))
        #expect(values[1].isApproximately(7.5, tolerance: 0.001))
    }

    @Test
    func spanPositionAndBaselineUseTheNewLineHeightAndRetainInheritedSpacing() throws {
        let svg = try parse(
            """
            <text font-size="20" style="line-height:1.5" letter-spacing=".25lh">S\
            <tspan x="1lh" font-size="12" word-spacing=".25rlh" baseline-shift=".5lh">T</tspan></text>
            """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let last = try #require(text.runs.last)
        guard case .span(let span) = last else {
            Issue.record("Missing tspan")
            return
        }
        let builder = LayerTree.Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        let parent = builder.createState(for: text, inheriting: root)
        let child = builder.createState(for: span, inheriting: parent)
        let x = try #require(span.xList.first)
        #expect(x.isApproximately(18, tolerance: 0.001))
        #expect(child.letterSpacing.isApproximately(7.5, tolerance: 0.001))
        #expect(child.wordSpacing.isApproximately(5, tolerance: 0.001))
        #expect(child.baselineShifts.map(\.shift) == [.length(.absolute(9))])
    }

    @Test
    func maskRegionUsesTheLineHeightOfTheDefinitionAndTheRoot() throws {
        let result = try commands(
            """
            <defs font-size="40" style="line-height:1.75">
              <mask id="m" maskUnits="userSpaceOnUse" font-size="50%" x=".5lh" y=".25rlh" width="2lh" height="2rlh">
                <rect width="120" height="90" fill="white"/>
              </mask>
            </defs>
            <rect width="120" height="90" style="line-height:8px" mask="url(#m)"/>
            """
        )
        let masks = result.compactMap { command -> [Command]? in
            if case .clipToMask(let contents) = command { return contents }
            return nil
        }
        let mask = try #require(masks.first)
        let clips = mask.compactMap { command -> LayerTree.Rect? in
            if case .setClip(let shapes, _) = command { return shapes.first?.path.bounds }
            return nil
        }
        let region = try #require(clips.first)
        #expect(region.x.isApproximately(17.5, tolerance: 0.001))
        #expect(region.y.isApproximately(5, tolerance: 0.001))
        #expect(region.width.isApproximately(70, tolerance: 0.001))
        #expect(region.height.isApproximately(40, tolerance: 0.001))
    }
}
