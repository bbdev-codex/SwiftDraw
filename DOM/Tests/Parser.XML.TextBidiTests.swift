// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing
@testable import SwiftDrawDOM

struct ParserXMLTextBidiTests {
    @Test(
        arguments: [
            ("normal", .normal), ("embed", .embed), ("isolate", .isolate), ("plaintext", .plaintext),
            ("bidi-override", .override), ("isolate-override", .isolateOverride),
            ("BIDI-OVERRIDE", .override), ("rtl", nil),
        ] as [(String, DOM.UnicodeBidi?)]
    )
    func unicodeBidiIsSeparateFromDirection(_ value: String, _ expected: DOM.UnicodeBidi?) throws {
        let svg = try DOM.SVG.parse(
            xml: #"<svg width="200" height="60"><text unicode-bidi="\#(value)" direction="rtl">ABC</text></svg>"#
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        #expect(text.attributes.direction == .rtl)
        #expect(text.attributes.unicodeBidi == expected)
    }

    @Test
    func importantDeclarationsBeatPresentationAndInlineFallbacks() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="200" height="60">
                  <style>text { unicode-bidi:bidi-override !important }</style>
                  <text unicode-bidi="embed" style="unicode-bidi:plaintext" direction="rtl">ABC</text>
                </svg>
                """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        #expect(DOM.presentationAttributes(for: text, styles: svg.styles).unicodeBidi == .override)
    }
}
