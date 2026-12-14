// SwiftDraw fork • Decorations on SVG text. See LICENSE.txt.

#if canImport(CoreText)
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeTextDecorationTests {
    private typealias Item = LayerTree.Layer.Contents

    private func contents(_ body: String) throws -> [Item] {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="260" height="120" font-size="20" font-family="Helvetica">
                  \(body)
                </svg>
                """
        )
        func flatten(_ node: LayerTree.Layer) -> [Item] {
            node.contents.flatMap { item -> [Item] in
                if case .layer(let child) = item { return flatten(child) }
                return [item]
            }
        }
        return flatten(LayerTree.Builder(svg: svg).makeLayer())
    }

    @Test
    func underlineAndOverlineAreBehindTextAndStrikeIsInFront() throws {
        let items = try contents(
            """
            <text x="20" y="42" text-decoration="underline overline line-through">Hi</text>
            """
        )
        try #require(items.count == 3)
        guard case .shape(.path(let behind), _, _) = items[0],
            case .text("Hi", _, _) = items[1],
            case .shape(.path(let strike), _, _) = items[2]
        else {
            Issue.record("Unexpected decoration paint order")
            return
        }
        #expect(behind.segments.count == 10)
        #expect(behind.bounds.minY < 30)
        #expect(behind.bounds.maxY.isApproximately(44.5, tolerance: 0.001))
        #expect(strike.bounds.height.isApproximately(1, tolerance: 0.001))
        #expect(strike.bounds.minY > 32 && strike.bounds.maxY < 42)
        #expect(strike.bounds.width.isApproximately(behind.bounds.width, tolerance: 0.001))
    }

    @Test
    func nestedDecorationUsesTheDeclaringElementsPaint() throws {
        let items = try contents(
            """
            <text x="8" y="40" fill="blue" text-decoration="underline"><tspan fill="red">A</tspan><tspan fill="red" text-decoration="underline">B</tspan></text>
            """
        )
        let colors = items.compactMap { item -> LayerTree.FillAttributes.Fill? in
            guard case .shape(_, _, let fill) = item else { return nil }
            return fill.fill
        }
        #expect(
            colors == [
                .color(.rgba(r: 0, g: 0, b: 1, a: 1, space: .srgb)),
                .color(.rgba(r: 1, g: 0, b: 0, a: 1, space: .srgb)),
            ]
        )
    }

    @Test
    func childUnderlineDoesNotRepaintAnAncestorStrike() throws {
        let items = try contents(
            """
            <text x="8" y="40" fill="blue" text-decoration="line-through">
              <tspan fill="red" text-decoration="underline"><tspan text-decoration="none">A</tspan></tspan>
            </text>
            """
        )
        let colors = items.compactMap { item -> LayerTree.FillAttributes.Fill? in
            guard case .shape(_, _, let fill) = item else { return nil }
            return fill.fill
        }
        #expect(
            colors == [
                .color(.rgba(r: 1, g: 0, b: 0, a: 1, space: .srgb)),
                .color(.rgba(r: 0, g: 0, b: 1, a: 1, space: .srgb)),
            ]
        )
    }

    @Test
    func groupDecorationUsesTheFirstTextElementsPaint() throws {
        let items = try contents(
            """
            <g fill="blue" text-decoration="underline"><text fill="red" x="8" y="32">Read</text></g>
            """
        )
        guard case .shape(_, _, let fill) = try #require(items.first) else {
            Issue.record("Expected underline geometry")
            return
        }
        #expect(fill.fill == .color(.rgba(r: 1, g: 0, b: 0, a: 1, space: .srgb)))
    }

    @Test
    func rotationAndVerticalOffsetsMoveTheUnderlineWithTheGlyph() throws {
        let items = try contents(
            """
            <text x="25" y="40" dy="0 12" rotate="0 90" text-decoration="underline">HH</text>
            """
        )
        let boxes = items.compactMap { item -> LayerTree.Rect? in
            guard case .shape(let shape, _, _) = item else { return nil }
            return shape.bounds
        }
        try #require(boxes.count == 2)
        #expect(boxes[0].height.isApproximately(1, tolerance: 0.001))
        #expect(boxes[1].width.isApproximately(1, tolerance: 0.001))
        #expect(boxes[1].minY.isApproximately(52, tolerance: 0.001))
        #expect(boxes[1].height > 10)
    }

    @Test
    func curvedTextProjectsOneDecorationCellPerGlyph() throws {
        let items = try contents(
            """
            <text text-decoration="underline"><textPath path="M 10 50 Q 100 90 230 50">ABC</textPath></text>
            """
        )
        guard case .shape(.path(let underline), _, _) = try #require(items.first) else {
            Issue.record("Expected curved underline geometry")
            return
        }
        #expect(underline.segments.count == 15)
        #expect(underline.bounds.height > 5)
        #expect(items.count == 2)
    }
}
#endif
