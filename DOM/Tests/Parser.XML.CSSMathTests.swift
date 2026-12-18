// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct ParserXMLCSSMathTests {

    @Test(
        arguments: [
            ("calc(1px + 2px)", "3.0px"), ("CALC( 10px - 4px )", "6.0px"), ("calc(2 * 3)", "6.0"),
            ("calc(2*3px)", "6.0px"), ("calc(9px/3)", "3.0px"), ("calc(1px - -2px)", "3.0px"),
            ("calc((1px + 2px) * 2)", "6.0px"), ("calc(1px + 2px * 2)", "5.0px"), ("calc(calc(1px) + 1px)", "2.0px"),
            ("calc(8px - 2px - 1px)", "5.0px"), ("calc(24px / 2 / 3)", "4.0px"), ("-webkit-calc(1px + 1px)", "2.0px"),
            ("min(3px, 2px, 5px)", "2.0px"), ("max(3px,2px)", "3.0px"), ("clamp(1px, 5px, 3px)", "3.0px"),
            ("clamp(4px, 1px, 3px)", "4.0px"), ("calc(min(1px, 2px) + max(1px, 2px))", "3.0px"),
            ("calc(1in + 6pt)", "104.0px"), ("calc(50% + 25%)", "75.0%"), ("calc(2em - 1em)", "1.0em"),
            ("calc(1px + 0%)", "1.0px"), ("calc(0.25turn + 30deg)", "120.0deg"), ("calc(1e2px)", "100.0px"),
            // in place of a term of another function, and more than one
            ("translate(calc(1px + 1px), min(4px, 5px))", "translate(2.0px, 4.0px)"),
            ("rgb(calc(100 + 155) 0 0)", "rgb(255.0 0 0)"), ("calc(1px + 1px) calc(2 * 2px)", "2.0px 4.0px"),
            ("url(calc(1px)) calc(1px)", "url(calc(1px)) 1.0px"),
        ] as [(String, String)]
    )
    func writesTheResult(value: String, result: String) {
        #expect(XMLParser.CSSMath.simplify(value) == result)
    }

    @Test(arguments: [
        // unlike units wait for the element
        "calc(100% - 10px)", "calc(1em + 1px)", "min(50%, 10px)", "clamp(16px, 4vw, 32px)",
        // types that cannot be added, multiplied or divided
        "calc(1px + 2)", "calc(1px * 2px)", "calc(2 / 1px)", "calc(1deg + 1px)", "min(1, 1px)",
        // malformed
        "calc()", "calc(1px+2px)", "calc(1px +2px)", "calc(1px 2px)", "calc(1px + )", "calc(* 2)", "calc(1px / 0)",
        "calc(1px", "min()", "min(1px,)", "clamp(1px, 2px)", "clamp(1px, 2px, 3px, 4px)",
        "calc(\"1px\")", "calc(1e999px)", "calc(var(--x))",
        // not one of the functions
        "xcalc(1px)", "none", "",
    ])
    func leavesTheRest(_ value: String) {
        #expect(XMLParser.CSSMath.simplify(value) == value)
    }

    @Test
    func nestingIsLimited() {
        func nested(_ depth: Int) -> String {
            String(repeating: "calc(", count: depth) + "1px" + String(repeating: ")", count: depth)
        }
        #expect(XMLParser.CSSMath.simplify(nested(20)) == "1.0px")
        #expect(XMLParser.CSSMath.simplify(nested(20_000)) == nested(20_000))
    }

    @Test(.timeLimit(.minutes(1)))
    func unclosedParenthesesAreReadOnce() {
        let open = "calc(" + String(repeating: "(", count: 400_000)
        #expect(XMLParser.CSSMath.simplify(open) == open)
        #expect(XMLParser.CSSMath.simplify(open + " calc(1px + 1px)") == open + " 2.0px")
        #expect(XMLParser.CSSMath.simplify("a(calc(1px + 1px)) ) calc(2px") == "a(2.0px) ) calc(2px")
    }

    private func parse(_ elements: String, style: String = "") throws -> DOM.SVG {
        try DOM.SVG.parse(
            data: Data(
                """
                <svg width="200" height="100"><style>\(style)</style>\(elements)</svg>
                """.utf8
            )
        )
    }

    @Test(
        arguments: [
            (#"<rect x="calc(50% - 10px)" width="calc(100% - 20px)" height="max(10%, 4px)"/>"#, ""),
            (#"<rect style="x:calc(50% - 10px);width:calc(100% - 20px);height:max(10%, 4px)"/>"#, ""),
            ("<rect/>", "rect { x: calc(50% - 10px); width: calc(100% - 20px); height: max(10%, 4px) }"),
            (
                "<rect/>",
                ":root{--gap:10px} rect{x:calc(50% - var(--gap));width:calc(100% - 2*var(--gap));height:max(10%, 4px)}"
            ),
        ] as [(String, String)]
    )
    func geometryUsesTheViewport(element: String, style: String) throws {
        let rect = try #require(try parse(element, style: style).childElements.first as? DOM.Rect)
        #expect(rect.x == 90)
        #expect(rect.width == 180)
        #expect(rect.height == 10)
    }

    private func attributes(_ style: String, parent: String = "") throws -> DOM.PresentationAttributes {
        let svg = try parse(#"<g style="\#(parent)"><path d="M0 0H9" style="\#(style)"/></g>"#)
        let path = try #require((svg.childElements.first as? DOM.Group)?.childElements.first)
        return DOM.presentationAttributes(for: path, styles: svg.styles)
    }

    @Test
    func presentationPropertiesUseTheResult() throws {
        let values = try attributes(
            """
            opacity: calc(1 / 4); stroke-width: calc(2 * 1.5px); stroke-dasharray: calc(1px + 1px) 4; \
            fill: rgb(calc(250 + 5), 0, 0); transform: translate(calc(2 * 4px), 1px)
            """
        )
        #expect(values.opacity == 0.25)
        #expect(values.strokeWidth == 3)
        #expect(values.strokeDashArray == [.absolute(2), .absolute(4)])
        #expect(values.fill == .color(.rgbi(255, 0, 0, 1)))
        #expect(values.transform == [.translate(tx: 8, ty: 1)])
    }

    @Test(
        arguments: [
            ("calc(1em + 4px)", 24), ("clamp(10px, 50%, 12px)", 10), ("max(1em, 1rem)", 20), ("calc(2 * 1em)", 40),
            // half of the width of 200
            ("min(50vw, 30px)", 30), ("calc(1em - 400px)", 0),
        ] as [(String, DOM.Float)]
    )
    func fontSizeIsComputedFromTheParent(value: String, size: DOM.Float) throws {
        let font = try #require(DOM.FontSize(value))
        let document = DOM.DocumentLengths(viewport: .init(width: 200, height: 100))
        #expect(font.checkedSize(inheriting: .init(size: 20), document: document) == size)
    }

    @Test(arguments: ["calc(1em + 4)", "calc(1em", "min(1px, red)", "calc(90deg)"])
    func fontSizeRefusesInvalidTerms(_ value: String) {
        #expect(DOM.FontSize(value) == nil)
    }

    @Test
    func gradientCoordinateKeepsOneUnit() throws {
        let svg = try parse(
            """
            <defs>
              <linearGradient id="a" x1="calc(20% + 30%)" x2="calc(2 * 4)"><stop/></linearGradient>
              <linearGradient id="b" x1="calc(20% + 3px)"><stop/></linearGradient>
            </defs>
            """
        )
        let a = try #require(svg.defs.linearGradients.first { $0.id == "a" })
        #expect(a.x1 == 0.5)
        #expect(a.x2 == 8)
        #expect(try #require(svg.defs.linearGradients.first { $0.id == "b" }).x1 == 0)
    }
}
