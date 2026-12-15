// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw
#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct LayerTreeContextPaintTests {
    private func document(_ body: String) -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="120" height="20">\(body)</svg>
        """
    }

    private func shapes(in body: String) throws -> [(LayerTree.StrokeAttributes, LayerTree.FillAttributes)] {
        let dom = try DOM.SVG.parse(xml: document(body))
        var paints = [(LayerTree.StrokeAttributes, LayerTree.FillAttributes)]()
        func visit(_ layer: LayerTree.Layer) {
            for item in layer.contents {
                switch item {
                case let .shape(_, stroke, fill): paints.append((stroke, fill))
                case let .layer(nested): visit(nested)
                default: break
                }
            }
        }
        visit(LayerTree.Builder(svg: dom).makeLayer())
        return paints
    }

    @Test
    func formattingPreservesBothContextPaintsInTheDefinition() throws {
        let dom = try DOM.SVG.parse(
            xml: document(
                """
                <defs>
                    <rect id="bar" width="10" height="10" fill=" Context-Stroke " stroke="CONTEXT-fill"/>
                </defs>
                <use href="#bar" fill="blue" stroke="green"/>
                """
            )
        )
        let formatter = XML.Formatter.SVG(formatter: .init(precision: .maximum))
        let element = try formatter.makeElement(from: dom)
        let xml = XML.Formatter(spaces: 2).encodeRootElement(element)
        #expect(xml.contains(#"fill="context-stroke""#))
        #expect(xml.contains(#"stroke="context-fill""#))
        let parsed = try DOM.SVG.parse(xml: xml)
        let copy = try formatter.makeElement(from: parsed)
        #expect(XML.Formatter(spaces: 2).encodeRootElement(copy) == xml)
    }

    @Test
    func outsideAContextBothPaintsAreEmpty() throws {
        let painted = try shapes(
            in: """
                <g fill="orange" stroke="lime">
                  <rect width="40" height="20" fill="context-stroke" stroke="context-fill"/>
                </g>
                """
        )
        #expect(painted.allSatisfy { $0.0.color == .color(.none) && $0.1.fill == .color(.none) })
    }

    @Test
    func aUseBindsBothPaintsIndependentlyAtEachInstance() throws {
        let all = try shapes(
            in: """
                <style>.badge { stroke: context-FILL; fill: Context-Stroke; }</style>
                <defs>
                  <g id="swatch" color="orange"><rect width="40" height="20" class="badge"/></g>
                </defs>
                <use href="#swatch" stroke="currentColor" color="blue" fill="red"/>
                <use href="#swatch" x="40" stroke="lime" fill="none"/>
                <rect x="80" width="20" height="20" stroke="red" fill="blue"/>
                <rect x="100" width="20" height="20" fill="lime"/>
                """
        )
        try #require(all.count == 4)
        #expect(all[0].0.color == all[2].0.color)
        #expect(all[0].1.fill == all[2].1.fill)
        #expect(all[1].0.color == all[3].0.color)
        #expect(all[1].1.fill == all[3].1.fill)
    }

    @Test
    func nestedInstancesFollowTheCallingPaintAndItsColorFallback() throws {
        let all = try shapes(
            in: """
                <defs>
                  <rect id="tile" color="red" width="40" height="20" fill="context-stroke" stroke="context-fill"/>
                  <use id="row" href="#tile" color="purple" stroke="context-fill" fill="context-stroke"/>
                </defs>
                <use href="#row" fill="url(#absent) currentColor" stroke="blue" color="lime"/>
                <rect x="80" width="40" height="20" fill="lime" stroke="blue"/>
                """
        )
        try #require(all.count == 2)
        #expect(all[0].0.color == all[1].0.color)
        #expect(all[0].1.fill == all[1].1.fill)
    }

    @Test
    func theMarkerInheritsFromItsDefinitionAndGetsPaintFromTheConnector() throws {
        let all = try shapes(
            in: """
                <defs fill="context-stroke">
                  <marker id="end" markerWidth="12" markerHeight="12" stroke="context-fill">
                    <path d="M0 0L10 6L0 12Z" fill-opacity=".5"/>
                  </marker>
                  <path id="p" d="M0 10H50" stroke="context-fill" fill="red" stroke-opacity=".2" marker-end="url(#end)"/>
                </defs>
                <use href="#p" fill="blue"/>
                <path d="M80 2V10" fill="blue" stroke="red" fill-opacity=".5"/>
                """
        )
        try #require(all.count == 3)
        #expect(all[1].0.color == all[2].0.color)
        #expect(all[1].1.fill == all[2].1.fill)
    }
}
