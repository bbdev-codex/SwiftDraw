// SwiftDraw fork • References and links inside SVG text. See LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDrawDOM

struct InlineReferenceTests {
    private func parse(_ body: String) throws -> DOM.Text? {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="200" height="70">
                  \(body)
                </svg>
                """
        )
        return svg.childElements.compactMap { $0 as? DOM.Text }.first
    }

    @Test(arguments: ["href", "xlink:href"])
    func forwardReferenceUsesCharacterDataAndLocalStyling(_ href: String) throws {
        let text = try #require(
            try parse(
                """
                <text><tref \(href)="#source" x="34" fill="blue" xml:space="preserve">ignored</tref></text>
                <defs>
                  <text id="source" fill="red">First  <tspan fill="green">second</tspan>!</text>
                  <text id="source">Wrong duplicate</text>
                </defs>
                """
            )
        )
        #expect(text.value == "First  second!")
        guard case .span(let span) = try #require(text.runs.first) else {
            Issue.record("Expected an inline text reference")
            return
        }
        #expect(span.xList == [34])
        #expect(span.attributes.fill == .color(.keyword(.blue)))
        #expect(span.runs.count == 1)
    }

    @Test
    func acceptsLocalReferencesToNonTextElements() throws {
        let text = try parse(
            """
            <defs><rect id="source" width="10" height="10">Status</rect></defs>
            <text>Current <tref href="#source"/></text>
            """
        )
        #expect(text?.value == "Current Status")
    }

    @Test(arguments: ["#missing", "other.svg#source", "https://example.org/a.svg#source", "file:///tmp/a.svg#source"])
    func unresolvedOrExternalReferencesNeverAliasLocalIDs(_ address: String) throws {
        let text = try parse(
            """
            <defs><text id="source">Unexpected</text></defs>
            <text>First<tref href="\(address)">ignored</tref> second</text>
            """
        )
        #expect(text?.value == "First second")
    }

    @Test
    func doesNotExpandNestedOrCyclicReferences() throws {
        let text = try parse(
            """
            <defs>
              <text id="a">One<tref href="#b"/></text>
              <text id="b">Two<tref href="#a"/></text>
            </defs>
            <text><tref href="#a"/> / <tref href="#b"/></text>
            """
        )
        #expect(text?.value == "One / Two")
    }

    @Test
    func labelMarkupDoesNotEscapeItsForeignObject() throws {
        let text = try parse(
            """
            <foreignObject id="source" width="50" height="20">
                <div xmlns="http://www.w3.org/1999/xhtml" id="data">Private</div>
            </foreignObject>
            <text>Keep<tref href="#source"/><tref href="#data"/></text>
            """
        )
        #expect(text?.value == "Keep")
    }

    @Test
    func linkTextKeepsDescendantSpansAndSelectorStyles() throws {
        let text = try #require(
            try parse(
                """
                <style>text a { fill:blue }</style>
                <text>Visit <a href="https://example.org"><tspan>the</tspan> library</a> today.</text>
                """
            )
        )
        #expect(text.value == "Visit the library today.")
        try #require(text.runs.count == 3)
        guard case .span(let link) = text.runs[1] else {
            Issue.record("Expected inline link styles")
            return
        }
        #expect(DOM.presentationAttributes(for: link, styles: []).fill == .color(.keyword(.blue)))
        #expect(link.runs.count == 2)
    }

    @Test
    func hiddenReferencesSkipResolution() throws {
        var limits = SVGResourceLimits()
        limits.maxReferences = 0
        let text = try SVGResourceBudget.run(configuration: limits) {
            try parse(
                """
                <style>tref { display:none }</style>
                <defs><text id="source">Invisible</text></defs>
                <text>Keep<tref href="#source"/></text>
                """
            )
        }
        #expect(text?.value == "Keep")
    }

    @Test
    func localReferencesChargeTheDocumentBudget() {
        var limits = SVGResourceLimits()
        limits.maxReferences = 1
        #expect(throws: SVGResourceLimitError(resource: .references, limit: 1)) {
            try SVGResourceBudget.run(configuration: limits) {
                try parse(
                    """
                    <defs><text id="source">Repeat</text></defs>
                    <text><tref href="#source"/><tref href="#source"/></text>
                    """
                )
            }
        }
    }

    @Test
    func nestedTextLinksAreChargedAsRecursiveText() {
        let body = String(repeating: "<a>", count: 16) + "abc" + String(repeating: "</a>", count: 16)
        #expect(throws: SVGResourceLimitError(resource: .recursiveDepth, limit: 16)) {
            try SVGResourceBudget.run(configuration: .default) {
                try parse("<text>\(body)</text>")
            }
        }
    }
}
