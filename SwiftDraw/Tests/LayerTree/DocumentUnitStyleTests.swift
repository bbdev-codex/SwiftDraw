// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDraw
import SwiftDrawDOM
import Testing

struct DocumentUnitStyleTests {
    private func parse(_ body: String, root: String = "") throws -> DOM.SVG {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="400" height="200" \(root)>
              \(body)
            </svg>
            """
        return try DOM.SVG.parse(data: Data(xml.utf8))
    }

    @Test(arguments: [
        ("2rem", "1.5rem", Float(32), Float(48)),
        ("5vw", "3ch", 20, 30),
        ("10vh", "3ric", 20, 60),
        ("2em", "3rch", 32, 48),
        ("2rem", "1.5ic", 32, 48),
        ("12.7q", "2.5vmax", 12, 10),
    ])
    func fontSizesUseOneDocumentForGeometryAndText(
        _ outer: String,
        _ inner: String,
        _ rootSize: Float,
        _ childSize: Float
    ) throws {
        let svg = try parse(
            #"<text font-size="\#(inner)" x="1em" y="2rem">W</text>"#,
            root: #"font-size="\#(outer)""#
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        #expect(text.x == childSize)
        #expect(text.y == 2 * rootSize)
        let builder = LayerTree.Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        #expect(root.fontSize == rootSize)
        let state = builder.createState(for: text, inheriting: root)
        #expect(state.fontSize == childSize)
    }

    @Test
    func strokesAndSpacingInheritResolvedLengthsAcrossAChangeOfTypeSize() throws {
        let svg = try parse(
            """
            <style>.mark { stroke-width: .125rem; letter-spacing: 1ch; word-spacing: 2vb }</style>
            <g class="mark" font-size="20" stroke="red" stroke-dasharray="2vw 1rem 1ch" stroke-dashoffset="-1ric">
                <path font-size="50" d="M0 4H400"/>
            </g>
            """,
            root: #"font-size="24""#
        )
        let builder = LayerTree.Builder(svg: svg)
        let group = try #require(svg.childElements.first as? DOM.Group)
        let state = builder.createState(for: group, inheriting: .init())
        let path = try #require(group.childElements.first)
        let child = builder.createState(for: path, inheriting: state)
        #expect(child.fontSize == 50)
        #expect(child.strokeWidth == 3)
        #expect(child.letterSpacing == 10)
        #expect(child.wordSpacing == 4)
        #expect(child.strokeDashOffset == .absolute(-24))
        #expect(child.strokeDashArray == [.absolute(8), .absolute(24), .absolute(10)])
    }

    @Test(arguments: [("1vw", Float(4)), (".5rem", 16), (".125em", 4)])
    func markerAndItsAncestorsUseTheSameDocumentAsTheDrawing(_ width: String, _ expected: Float) throws {
        let svg = try parse(
            """
            <defs>
              <marker id="m" markerUnits="userSpaceOnUse" markerWidth="20" markerHeight="20"
                      stroke="red" stroke-width="\(width)">
                <path d="M0 10H20"/>
              </marker>
            </defs>
            <path d="M10 50H100" stroke="blue" font-size="8" marker-end="url(#m)"/>
            """,
            root: #"font-size="2rem""#
        )
        func strokes(in layer: LayerTree.Layer) -> [Float] {
            layer.contents.flatMap { contents -> [Float] in
                switch contents {
                case .layer(let child): strokes(in: child)
                case .shape(_, let stroke, _): [stroke.width]
                default: []
                }
            }
        }
        #expect(strokes(in: LayerTree.Builder(svg: svg).makeLayer()) == [1, expected])
    }

    @Test(arguments: ["1e38in", "1e99", "1e38em", "1e38rem", "1e38vw", "3.4e38%"])
    func overflowingLengthsNeverReplaceAFiniteInheritedValue(_ value: String) throws {
        let svg = try parse(
            """
            <path d="M0 0H20" font-size="\(value)" stroke="red" stroke-width="\(value)"/>
            """,
            root: #"font-size="120" stroke-width="7""#
        )
        let builder = LayerTree.Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        let path = try #require(svg.childElements.first)
        let child = builder.createState(for: path, inheriting: root)
        #expect(child.strokeWidth == 7)
        #expect(child.fontSize == 120)
    }

    @Test
    func longSidesHaveAFiniteNormalizedDiagonal() throws {
        let svg = try parse(
            #"<circle cx="50%" cy="50%" r="25%" stroke="blue" stroke-width="1%"/>"#,
            root: #"viewBox="0 0 1e20 1e20""#
        )
        let circle = try #require(svg.childElements.first as? DOM.Circle)
        #expect(circle.r == 2.5e19)
        let builder = LayerTree.Builder(svg: svg)
        #expect(builder.viewportDiagonal == 1e20)
        let state = builder.createState(for: circle, inheriting: .init())
        #expect(abs(state.strokeWidth / 1e18 - 1) < 1e-6)
    }
}
