// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct ParserXMLCSSConditionTests {

    private func matches(_ query: String) -> Bool {
        DOM.StyleSheet.matchesMedia(query, viewport: .init(width: 600, height: 400))
    }

    @Test(arguments: [
        "(prefers-color-scheme: light)", "(PREFERS-COLOR-SCHEME:LIGHT)", "not (prefers-color-scheme: dark)",
        "screen and (prefers-color-scheme: light)", "only screen and (min-width: 600px)", "(prefers-color-scheme)",
        "(prefers-reduced-motion: reduce)", "(prefers-reduced-motion)",
        "(min-width: 600px)", "(max-width: 600px)", "(width: 600px)", "(min-width: 37.5em)", "(min-width:0)",
        "(width >= 600px)", "(width>599px)", "(400px <= width < 700px)", "(700px > width)", "(600px = width)",
        "(min-width: 500px) and (max-width: 700px)", "(min-width: 900px), (max-width: 700px)",
        "(min-width: 900px) or (height: 400px)", "((min-width: 900px) or (height: 400px)) and (width)",
        "not ((min-width: 900px) and (height: 400px))", "(not (min-width: 900px))",
        "(orientation: landscape)", "(aspect-ratio: 3/2)", "(min-aspect-ratio: 1 / 1)", "(aspect-ratio > 1.4)",
        "(hover: none)", "not (pointer)", "(scripting: none)", "(color)", "(min-color: 8)", "(color-gamut: p3)",
        "(monochrome: 0)", "not print", "not print and (min-width: 1px)", "all and (forced-colors: none)",
        // an unknown test on the side that does not matter
        "(future: yes) or (width: 600px)", "(future: yes), (width: 600px)",
    ])
    func matchesAPictureOfItsOwnSize(_ query: String) {
        #expect(matches(query))
    }

    @Test(arguments: [
        "(prefers-color-scheme: dark)", "(prefers-reduced-motion: no-preference)", "(min-width: 601px)",
        "(width < 600px)", "(600px < width < 700px)", "(orientation: portrait)", "(hover)", "(hover: hover)",
        "(any-pointer: fine)", "(monochrome)", "(grid)", "print and (min-width: 1px)", "(color-gamut: rec2020)",
        "not (prefers-color-scheme: light)", "not screen and (width: 600px)",
        // an unknown feature, unit or value decides nothing, even when negated
        "(future)", "not (future)", "(future: yes) and (width: 600px)", "(min-width: 10furlong)", "(min-width: wide)",
        "not (min-width: 600)", "(prefers-color-scheme: blue)", "(width: calc(600px))", "(min-resolution: 2dppx)",
        // malformed
        "(width: 600px", "and (width: 600px)", "(width: 600px) and", "(width) (height)", "screen (width)",
        "(width) and (height) or (color)", "screen and (width) or (height)", "not", "not not (width)", "()",
        "(: 600px)", "(width 600px)", "(1px < 2px < width)", "(\"width\")", "or", "only (width)",
    ])
    func doesNotMatch(_ query: String) {
        #expect(!matches(query))
    }

    @Test
    func darkPage() {
        DOM.StyleSheet.$colorScheme.withValue(.dark) {
            #expect(matches("(prefers-color-scheme: dark)"))
            #expect(!matches("(prefers-color-scheme: light)"))
        }
    }

    @Test
    func lengthsAreUnknownWithoutASize() {
        #expect(!DOM.StyleSheet.matchesMedia("(min-width: 1px)"))
        #expect(!DOM.StyleSheet.matchesMedia("not (min-width: 1px)"))
        #expect(!DOM.StyleSheet.matchesMedia("(orientation: landscape)"))
        #expect(DOM.StyleSheet.matchesMedia("(color)"))
    }

    @Test(arguments: [
        "(fill: red)", "(FILL: RED)", "(fill: red) and (stroke: none)", "(fill: bad) or (r: 4px)",
        "not (display: grid)", "((fill: red))", "(font: 12px serif)", "(mix-blend-mode: multiply)", "(--x: anything)",
        "(fill: var(--x))", "(fill: inherit)", "(fill: light-dark(red, blue))", "selector(a > b:not(.c))",
        "not selector(a:has(b))", "(background: red)", "(fill: \")\") or (opacity: 1)",
    ])
    func supports(_ condition: String) {
        #expect(DOM.StyleSheet.supports(condition, parser: XMLParser()))
    }

    @Test(arguments: [
        // github-readme-stats uses this to single out Firefox
        "(-moz-appearance: auto)", "(display: grid)", "(fill: bad)", "(fill)", "(unknown: 1)", "(unknown: var(--x))",
        "(font: 12px)", "selector(a:has(b))", "selector(a:not(:has(b)))", "selector(>)", "font-tech(color-COLRv1)",
        "(fill: red) and (unknown: 1)", "not (fill: red)", "(fill: red) and", "fill: red", "", "(fill: red",
        "(r: -)", "(fill: red) or (stroke: none) and (r: 1px)",
    ])
    func doesNotSupport(_ condition: String) {
        #expect(!DOM.StyleSheet.supports(condition, parser: XMLParser()))
    }

    @Test
    func nestingIsLimited() {
        func nested(_ depth: Int, _ test: String) -> String {
            String(repeating: "(", count: depth) + test + String(repeating: ")", count: depth)
        }
        #expect(matches(nested(10, "width > 1px")))
        #expect(!matches(nested(5_000, "width > 1px")))
        #expect(!DOM.StyleSheet.supports(nested(5_000, "fill: red"), parser: XMLParser()))
    }

    private func fills(_ document: String) throws -> [DOM.Fill?] {
        let svg = try DOM.SVG.parse(data: Data(document.utf8))
        return svg.childElements.map { DOM.presentationAttributes(for: $0, styles: svg.styles).fill }
    }

    @Test
    func conditionalRulesFollowTheSizeOfTheDocument() throws {
        let style = """
            <style>
                .a { fill: red }
                @media (max-width: 400px) { .a { fill: lime } @supports (fill: lime) { .b { fill: blue } } }
                @media(min-width:401px){.b{fill:gray}}
                @supports not (fill: lime) { .b { fill: red } }
            </style>
            <path class="a" d="M0 0H1"/><path class="b" d="M0 0H1"/>
            """
        let lime = DOM.Fill.color(.keyword(.lime)), blue = DOM.Fill.color(.keyword(.blue))
        #expect(try fills(#"<svg width="400" height="10">\#(style)</svg>"#) == [lime, blue])
        // the size a viewBox gives, with or without one side
        #expect(try fills(#"<svg viewBox="0 0 300 10">\#(style)</svg>"#) == [lime, blue])
        #expect(
            try fills(#"<svg height="20" viewBox="0 0 300 10">\#(style)</svg>"#)
                == [.color(.keyword(.red)), .color(.keyword(.gray))]
        )
    }
}
