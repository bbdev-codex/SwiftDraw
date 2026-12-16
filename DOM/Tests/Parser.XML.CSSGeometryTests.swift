// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDrawDOM
import Testing

struct ParserXMLCSSGeometryTests {
    private func parse(_ body: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="120" height="48">
                  \(body)
                </svg>
                """
        )
    }

    @Test
    func stylesheetProvidesMissingGeometryAndReplacesPresentationValues() throws {
        let svg = try parse(
            """
            <style>
              .node { x: 12px; y: 8px; width: 40px; height: 32px; }
              .point { cx: 86px; cy: 24px; r: 14px; }
            </style>
            <rect class="node" fill="#176d98"/>
            <circle class="point" cx="6" cy="6" r="4" fill="#b84526"/>
            """
        )
        let circle = try #require(svg.childElements.last as? DOM.Circle)
        #expect(circle.cx == 86)
        #expect(circle.cy == 24)
        #expect(circle.r == 14)
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.x == 12)
        #expect(rect.y == 8)
        #expect(rect.width == 40)
        #expect(rect.height == 32)
    }

    @Test
    func geometryUsesOneCascadePerPropertyIncludingInlinePriority() throws {
        let svg = try parse(
            """
            <style>
              #node { width:40px; height:20px !important; x:5px; y:-6px; rx:4px }
              .mark { width:30px; height:10px !important; y:7px; rx:2px; ry:auto }
              rect { width:20px; x:4px !important }
            </style>
            <rect id="node" class="mark" width="1" height="2" x="3" y="4" rx="5" ry="6"
                  style="height:8px !important; height:7px; x:9px; x:11px !important"/>
            """
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.width == 40)
        #expect(rect.height == 8)
        #expect(rect.x == 11)
        #expect(rect.y == -6)
        #expect(rect.rx == 4)
        #expect(rect.ry == nil)
    }

    @Test
    func relativeGeometryUsesTheLocalFontAndNearestViewport() throws {
        let svg = try parse(
            """
            <style>
              :root { --edge:10%; --label:12px; font-size:20px }
              .dot { font-size:var(--label); cx:var(--edge); cy:50%; rx:1em; ry:.5rem }
              .icon { width:2em; height:1lh; font-size:15px; line-height:18px }
            </style>
            <svg width="30" height="18" viewBox="0 0 80 20">
              <ellipse class="dot" cx="2" cy="3" rx="4" ry="5"/>
              <image class="icon" href="data:image/png;base64,AA=="/>
            </svg>
            """
        )
        let nested = try #require(svg.childElements.first as? DOM.SVG)
        let ellipse = try #require(nested.childElements.first as? DOM.Ellipse)
        #expect(ellipse.cx == 8)
        #expect(ellipse.cy == 10)
        #expect(ellipse.rx == 12)
        #expect(ellipse.ry == 10)
        let image = try #require(nested.childElements.last as? DOM.Image)
        #expect(image.width == 30)
        #expect(image.height == 18)
    }

    @Test
    func rootSizingUsesTheMatchingStylesheetAndTheOriginalAttributeSelector() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="10" height="20">
                  <style>
                    svg[width="10"] { --columns:6em; font-size:20px; width:var(--columns); height:3em }
                    rect { width:50%; height:75% }
                  </style>
                  <rect/>
                </svg>
                """
        )
        #expect(svg.width == 120)
        #expect(svg.height == 60)
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.width == 60)
        #expect(rect.height == 45)
    }

    @Test
    func matchingNonGeometryAttributesDoesNotChangeTheXMLDocument() throws {
        let svg = try parse(
            """
            <style>
              * { x:8px; y:9px; width:25px; height:12px; cx:11px; r:10px; x1:4px; x2:2px; id:c }
            </style>
            <line x1="16" x2="21"/>
            <text x="30" y="22">Hi</text>
            <defs><radialGradient id="g" cx="20%" r="40%"/></defs>
            """
        )
        let line = try #require(svg.childElements.first as? DOM.Line)
        #expect(line.x1 == 16)
        #expect(line.x2 == 21)
        #expect(line.id == nil)
        let text = try #require(svg.childElements.last as? DOM.Text)
        #expect(text.xList == [30])
        #expect(text.yList == [22])
        let gradient = try #require(svg.defs.radialGradients.first)
        #expect(gradient.id == "g")
        #expect(gradient.cx == 0.2)
        #expect(gradient.r == 0.4)
    }

    @Test
    func badUnitsAndMalformedVariablesLeaveEarlierGeometryIntact() throws {
        let svg = try parse(
            """
            <style>rect { width:24px; height:30px; width:2 px; height:var(missing) }</style>
            <rect width="3" height="4" x="7" style="width:unknown; height:24%%; x:20 px"/>
            """
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.width == 24)
        #expect(rect.height == 30)
        #expect(rect.x == 7)
    }

    @Test(arguments: ["var(--missing)", "var(--bad)", "var(--missing, no-length)", "var(--n)px"])
    func computedLengthFailuresClearLowerPriorityGeometry(_ value: String) throws {
        let svg = try parse(
            """
            <style>
              :root { --bad:nope; --n:6 }
              rect { x: 4px; height:30px; height:\(value); width:12px !important }
              #box { x:\(value); rx:\(value); width:\(value) !important }
              circle { cy:2px; r:5px }
            </style>
            <rect id="box" x="2" height="4" width="5" rx="2" style="width:24px"/>
            <circle cy="5" r="3" style="cy:\(value); r:\(value)"/>
            """
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect((rect.x ?? 0) == 0)
        #expect(rect.rx == nil)
        #expect(rect.height == 0)
        #expect(rect.width == 0)
        let circle = try #require(svg.childElements.last as? DOM.Circle)
        #expect((circle.cy ?? 0) == 0)
        #expect(circle.r == 0)
    }

    @Test
    func xmlGeometryAcceptsVariablesWithoutExpandingIdsOrReferences() throws {
        let svg = try parse(
            """
            <g style="--side:12px; --x:20%; --link:#target">
              <rect id="var(--link)" x="var(--x)" width="var(--side)" height="var(--side)"/>
              <use href="var(--link)"/>
            </g>
            """
        )
        let group = try #require(svg.childElements.first as? DOM.Group)
        let rect = try #require(group.childElements.first as? DOM.Rect)
        #expect(rect.id == "var(--link)")
        #expect(rect.width == 12)
        #expect(rect.height == 12)
        #expect(rect.x == 24)
        let use = try #require(group.childElements.last as? DOM.Use)
        #expect(use.href.absoluteString == "var(--link)")
    }
}
