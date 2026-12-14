// SwiftDraw fork • Decorations on SVG text. See LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDrawDOM

struct ParserXMLTextDecorationTests {
    @Test(
        arguments: [
            ("none", []),
            (" none !important", []),
            ("overline", .overline),
            ("underline solid", .underline),
            ("OVERLINE underline", [.underline, .overline]),
            ("line-through underline overline", [.underline, .lineThrough, .overline]),
        ] as [(String, DOM.TextDecoration)]
    )
    func decorationLineSets(_ value: String, _ lines: DOM.TextDecoration) {
        #expect(DOM.TextDecoration(css: value) == lines)
    }

    @Test(arguments: ["", "underlineoverline", "underline, overline", "underline underline", "overline none"])
    func invalidDecorationListsDoNotAddInk(_ value: String) {
        #expect(DOM.TextDecoration(css: value) == nil)
    }

    @Test(
        arguments: [
            ("text-decoration-line:underline; text-decoration:line-through", .lineThrough),
            ("text-decoration:line-through; text-decoration-line:underline", .underline),
            ("text-decoration:none", []),
            ("text-decoration-line:overline !important; text-decoration:none", .overline),
        ] as [(String, DOM.TextDecoration)]
    )
    func stylesAndShorthandsFollowCascadeOrder(_ style: String, _ expected: DOM.TextDecoration) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="150" height="42">
                  <style>text { text-decoration: underline overline }</style>
                  <text text-decoration="overline" style="\(style)">Read</text>
                </svg>
                """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let merged = DOM.presentationAttributes(for: text, styles: svg.styles)
        #expect(merged.textDecoration == expected)
    }
}
