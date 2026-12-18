// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct StyleSheetPseudoClassTests {

    private typealias Selector = DOM.StyleSheet.ComplexSelector

    private static let document = """
        <svg id="root">
            <rect id="r1" class="a"/><circle id="c1"/><rect id="r2" class="a b"/><circle id="c2" class="b"/>
            <rect id="r3"/><g id="g1" class="a"><path id="p1"/><text id="t1">x</text></g><g id="g2"/>
        </svg>
        """

    /// The ids of the elements a selector matches, in document order
    private func matches(_ selector: String, in document: String = document) throws -> String {
        let root = try XML.SAXParser.parse(data: Data(document.utf8))
        let sheet = try XMLParser().parseStyleSheetElement("\(selector) { opacity: 0.5 }")
        let matcher = DOM.StyleSheet.Matcher(sheets: [sheet], root: root)
        var found = [String]()
        var pending = [root]
        while let element = pending.popLast() {
            if matcher.match(element)?.attributes.opacity != nil { found.append(element.attributes["id"] ?? "?") }
            pending += element.children.reversed()
        }
        return found.joined(separator: " ")
    }

    @Test(arguments: [
        ("svg > :not(rect)", "c1 c2 g1 g2"),
        ("rect:not(.a)", "r3"),
        (".a:not(.b)", "r1 g1"),
        (".a:not(.b, g)", "r1"),
        ("rect:not(:first-child):not(.b)", "r3"),
        ("svg *:not(svg > *)", "p1 t1"),
        (":not(*)", ""),
        (":is(circle, g)", "c1 c2 g1 g2"),
        (":is(.a, #c1) + rect", "r2"),
        ("g :is(path, text)", "p1 t1"),
        (":where(rect).b", "r2"),
        (":is(rect, :bad(, g)", ""),
        (":is(rect, >, g):not(.a)", "r3 g2"),
        // states that a picture does not have
        ("rect:not(:hover)", "r1 r2 r3"),
        ("rect:hover, circle:focus", ""),
    ])
    func matchesSelectorLists(_ selector: String, _ expected: String) throws {
        #expect(try matches(selector) == expected)
    }

    @Test(arguments: [
        ("svg > :nth-child(1)", "r1"),
        ("svg > :nth-child(odd)", "r1 r2 r3 g2"),
        ("svg > :nth-child(EVEN)", "c1 c2 g1"),
        ("svg > :nth-child( 3n + 1 )", "r1 c2 g2"),
        ("svg > :nth-child(-n+2)", "r1 c1"),
        ("svg > :nth-child(n+6)", "g1 g2"),
        ("svg > :nth-child(+2n-1)", "r1 r2 r3 g2"),
        ("svg > :nth-child(-2n)", ""),
        ("svg > :nth-last-child(-n+2)", "g1 g2"),
        ("rect:nth-of-type(2)", "r2"),
        ("rect:nth-of-type(2n+1)", "r1 r3"),
        ("rect:nth-last-of-type(1)", "r3"),
        ("svg > :first-of-type", "r1 c1 g1"),
        ("svg > :last-of-type", "c2 r3 g2"),
        ("g > :only-of-type", "p1 t1"),
        ("svg > :only-of-type", ""),
        ("svg > :empty", "r1 c1 r2 c2 r3 g2"),
        // not read: no match, but the rule is valid
        ("rect:nth-child(2n of .a), #c1", "c1"),
        ("rect:nth-child(99999999999), #c1", "c1"),
        ("svg:nth-child(1)", ""),
    ])
    func matchesPositions(_ selector: String, _ expected: String) throws {
        #expect(try matches(selector) == expected)
    }

    @Test(arguments: [
        // a class name that starts with a digit has to be escaped
        (#".\31 st"#, "1st"), (#".\000031st"#, "1st"), (#".w-1\/2"#, "w-1/2"), (#"[class="\31 st"]"#, "1st"),
        (#".\e9 t\E9"#, "été"), (#".a\:b"#, "a:b"),
    ])
    func escapes(_ selector: String, _ name: String) throws {
        #expect(try matches(selector, in: "<svg><g id=\"x\" class=\"\(name)\"/></svg>") == "x")
    }

    @Test(arguments: [
        ("rect:not(.a)", [0, 1, 1]), (":not(#r1, .a)", [1, 0, 0]), (":is(.a.b, rect) circle", [0, 2, 1]),
        (":where(#r1.a) circle", [0, 0, 1]), ("rect:nth-child(2n)", [0, 1, 1]), ("rect:first-of-type", [0, 1, 1]),
    ])
    func specificity(_ selector: String, _ expected: [Int]) throws {
        let result = try #require(Selector.parse(selector)).specificity
        #expect([result.a, result.b, result.c] == expected)
    }

    @Test(arguments: ["rect:not()", "rect:not(>)", "rect:not(.a", "rect:not(.a, ])"])
    func malformedNegationDropsTheRule(_ selector: String) {
        #expect(Selector.parseList(selector) == nil)
    }

    @Test
    func nestingIsLimited() {
        func nested(_ depth: Int) -> String {
            String(repeating: ":not(", count: depth) + "a" + String(repeating: ")", count: depth)
        }
        #expect(Selector.parse(nested(7)) != nil)
        #expect(Selector.parse(nested(8)) == nil)
        #expect(Selector.parse(nested(5000)) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func manySiblingsAreCountedOnce() throws {
        let document = "<svg>" + String(repeating: "<a/><b/>", count: 20_000) + "<a id=\"x\"/></svg>"
        #expect(try matches("a:nth-of-type(20001):nth-last-of-type(1)", in: document) == "x")
        #expect(try matches("a:not(b ~ b ~ a:not(#x)):last-child", in: document) == "x")
    }
}
