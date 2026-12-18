// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct DOMStyleSheetAnimationTests {

    private func parse(_ style: String, _ elements: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            data: Data(#"<svg width="200" height="100"><style>\#(style)</style>\#(elements)</svg>"#.utf8)
        )
    }

    private func opacity(_ animation: String, inline: String = "", rules: String = "") throws -> DOM.Float? {
        let svg = try parse(
            """
            @keyframes fade { from { opacity: .1 } 50% { opacity: .5 } to { opacity: .9 } }
            @keyframes other { to { opacity: .7 } }
            @keyframes partial { from { opacity: .1 } to { fill: red } }
            .a { opacity: 0; \(animation) } \(rules)
            """,
            #"<path class="a" d="M0 0H9" style="\#(inline)"/>"#
        )
        return DOM.presentationAttributes(for: try #require(svg.childElements.first), styles: svg.styles).opacity
    }

    @Test(
        arguments: [
            ("animation: fade 1s forwards", 0.9), ("animation: 0.3s ease-in-out 1200ms both fade", 0.9),
            ("animation: fade .5s cubic-bezier(.1, .2, .3, 1) forwards", 0.9), ("animation: 'fade' 1s forwards", 0.9),
            ("-webkit-animation: fade 1s forwards", 0.9), ("ANIMATION: fade 0s FORWARDS", 0.9),
            ("animation-name: fade; animation-fill-mode: forwards", 0.9),
            ("animation: fade 1s; animation-fill-mode: forwards", 0.9),
            // the direction of the last iteration
            ("animation: fade 1s reverse forwards", 0.1), ("animation: fade 1s 3 alternate forwards", 0.9),
            ("animation: fade 1s 2 alternate forwards", 0.1), ("animation: fade 1s 2 alternate-reverse both", 0.9),
            ("animation: fade 1s 0 forwards", 0.1),
            // later animations and later properties win; a shorter list repeats
            ("animation: fade 1s forwards, other 1s forwards", 0.7), ("animation: fade 1s forwards, other 1s", 0.9),
            ("animation: fade 1s, other 1s; animation-fill-mode: forwards", 0.7),
            ("animation: other 1s forwards; animation: fade 1s forwards", 0.9),
        ] as [(String, DOM.Float)]
    )
    func anAnimationThatEndsLeavesItsLastKeyframe(animation: String, expected: DOM.Float) throws {
        #expect(try opacity(animation) == expected)
    }

    @Test(arguments: [
        "", "animation: fade 1s", "animation: fade 1s backwards", "animation: fade 1s infinite forwards",
        "animation: fade 1s paused forwards", "animation: fade 1s 1.5 forwards", "animation: missing 1s forwards",
        "animation: none", "animation: fade 1s forwards; animation: none", "animation: Fade 1s forwards",
        "animation: partial 1s forwards", "animation: fade 1s forwards; animation-name: none",
        "animation: fade 1s forwards; animation: unset",
    ])
    func anyOtherAnimationLeavesTheAuthoredValue(_ animation: String) throws {
        #expect(try opacity(animation) == 0)
    }

    @Test
    func prioritiesOfTheCascade() throws {
        // above the style attribute, below an important declaration
        #expect(try opacity("animation: fade 1s forwards", inline: "opacity: .3") == 0.9)
        #expect(try opacity("", inline: "opacity: .3; animation: fade 1s forwards") == 0.9)
        #expect(try opacity("animation: fade 1s forwards", inline: "opacity: .3 !important") == 0.3)
        #expect(try opacity("animation: fade 1s forwards", rules: "path { opacity: .4 !important }") == 0.4)
        #expect(try opacity("animation: fade 1s forwards", inline: "animation: none") == 0)
        #expect(try opacity("animation: fade 1s forwards !important", inline: "animation: none") == 0.9)
        #expect(try opacity("animation: fade 1s forwards", inline: "animation-delay: 450ms") == 0.9)
        // an important declaration within a keyframe is an error; the last block of a name counts
        #expect(
            try opacity("animation: fade 1s forwards", rules: "@keyframes fade { to { opacity: .6 !important } }") == 0
        )
        #expect(
            try opacity("animation: fade 1s forwards", rules: "@-webkit-keyframes fade { 0%, 100% { opacity: .6 } }")
                == 0.6
        )
    }

    @Test
    func sizesAndVariablesOfACard() throws {
        let svg = try parse(
            """
            :root { --full: 80%; --fill: forwards }
            .bar { animation: grow 1s ease-in-out var(--fill) }
            @keyframes grow { from { width: 0 } to { width: var(--full); font-size: 28px } }
            @media print { @keyframes grow { to { width: 1px } } }
            """,
            """
            <rect height="8" class="bar" style="animation-delay: 450ms"/>
            <text class="bar" font-size="3" style="letter-spacing: .5em">8</text>
            """
        )
        #expect(try #require(svg.childElements.first as? DOM.Rect).width == 160)
        let text = try #require(svg.childElements.last)
        #expect(DOM.presentationAttributes(for: text, styles: svg.styles).fontSize == 28)
    }

    @Test
    func anAtRuleWithinKeyframesIsSkipped() {
        let nested = String(repeating: "@keyframes a {", count: 2_000)
        let blocks = XMLParser.parseCSSBlocks(nested + "to { opacity: 1 }" + String(repeating: "}", count: 2_000))
        #expect(blocks.keyframes.map(\.name) == ["a"])
        #expect(blocks.keyframes.first?.to.isEmpty == true)
        #expect(blocks.rules.isEmpty)
    }

    @Test
    func aLongListOfNamesIsCharged() {
        let names = Array(repeating: "fade 1s forwards", count: 20_000).joined(separator: ",")
        let keyframe = String(repeating: "opacity: 1;", count: 20_000)
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 8_000_000)) {
            try SVGResourceBudget.run(configuration: .untrusted) {
                _ = try parse(
                    "path { animation: \(names) } @keyframes fade { to { \(keyframe) } }",
                    "<path d='M0 0H9'/>"
                )
            }
        }
    }
}
