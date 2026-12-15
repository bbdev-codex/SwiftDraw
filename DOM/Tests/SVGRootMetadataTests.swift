// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

struct SVGRootMetadataTests {
    private func parse(_ attributes: String, _ body: String) throws -> DOM.SVG {
        let xml = "<svg width='100' height='20' \(attributes)>\(body)</svg>"
        return try DOM.SVG.parse(data: Data(xml.utf8))
    }

    @Test
    func usesTheFirstIDAndReferenceOrderWithoutChangingTheTitle() throws {
        let svg = try parse(
            """
            aria-labelledby=' chart&#x9;missing&#xA;status status '
            aria-label='Default' aria-describedby='units detail'
            """,
            """
            <title>Document title</title><desc>Short description</desc>
            <text id='detail'>Over the <tspan>last 24 hours</tspan>.</text>
            <text id='status'>Bui<tspan>ld</tspan> &amp; <tspan>test</tspan></text>
            <text id='status'>Duplicate</text>
            <text><tspan id='chart'>  Nightly  </tspan></text>
            <desc id='units'>Duration (ms)</desc>
            """
        )
        #expect(svg.title == "Document title")
        #expect(svg.accessibilityLabel == "Nightly Build & test")
        #expect(svg.accessibilityDescription == "Duration (ms) Over the last 24 hours.")
    }

    @Test(arguments: ["missing", "blank", "other.svg#caption", "#caption"])
    func unusableReferencesFallBackToPlainARIA(_ reference: String) throws {
        let svg = try parse(
            """
            aria-labelledby='\(reference)' aria-label='  Rate  &amp;   pulse  '
            aria-describedby='\(reference)' aria-description='  Per   minute '
            """,
            "<title id='caption'>Document</title><desc>Extra</desc><text id='blank'>  </text>"
        )
        #expect(svg.title == "Document")
        #expect(svg.accessibilityLabel == "Rate & pulse")
        #expect(svg.accessibilityDescription == "Per minute")
    }

    @Test
    func fallsBackToDirectMetadataEvenWhenTheRawDescriptionRepeatsTheTitle() throws {
        let svg = try parse(
            "aria-label=' ' aria-describedby='same' aria-description='Build  passed'",
            """
            <g><title>Other</title><desc>Hidden</desc></g><title id='same'>Build passed</title>
            <desc>All tests passed.</desc>
            """
        )
        #expect(svg.accessibilityLabel == "Build passed")
        #expect(svg.accessibilityDescription == "All tests passed.")
        let repeated = try parse("", "<title>Same</title><desc>  Same </desc>")
        #expect(repeated.accessibilityLabel == "Same")
        #expect(repeated.accessibilityDescription == "Same")
        let decorative = try parse("", "<text>Do not guess a label</text>")
        #expect(decorative.accessibilityLabel == nil)
        #expect(decorative.accessibilityDescription == nil)
    }

    @Test
    func keepsCanonicallyEquivalentIDsDistinctAndHonorsExactFirstMatches() throws {
        let svg = try parse(
            "aria-labelledby='e&#x301; é e&#x301;' aria-describedby='é e&#x301;'",
            """
            <text id='é'>First</text><text id='e&#x301;'>Second</text>
            <text id='é'>Duplicate</text><text id='e&#x301;'>Other</text>
            """
        )
        #expect(svg.accessibilityLabel == "Second First")
        #expect(svg.accessibilityDescription == "First Second")
        let excluded = try parse(
            "aria-labelledby='é e&#x301;'",
            """
            <script><text id='é'>Hidden</text></script>
            <text id='e&#x301;'>Second</text><text id='é'>Duplicate</text>
            """
        )
        #expect(excluded.accessibilityLabel == "Second")
    }

    @Test
    func attributeWhitespaceDoesNotInsertSpacesInAnInlineWord() throws {
        let svg = try parse(
            "aria-labelledby='x y z w'",
            """
            <text id='x'>Bu<tspan aria-label=' '>ild</tspan></text>
            <text id='y'>p<tspan aria-label='  ass   '>?</tspan>ed</text>
            <text id='z'>on <tspan aria-label=' '>main</tspan></text>
            <text id='w'>at<tspan> noon</tspan></text>
            """
        )
        #expect(svg.accessibilityLabel == "Build passed on main at noon")
    }

    @Test
    func selfReferenceUsesItsOwnAlternativeWithoutFollowingChains() throws {
        let svg = try parse(
            "id='root' aria-label='Open' aria-labelledby='root name icon' aria-describedby='note'",
            """
            <title>Original</title><text id='name' aria-labelledby='root'>map</text>
            <g id='icon' aria-labelledby='root'><title>North</title></g>
            <text id='note' aria-label='Ninety degrees'>90°</text>
            """
        )
        #expect(svg.accessibilityLabel == "Open map North")
        #expect(svg.accessibilityDescription == "Ninety degrees")
        let title = try parse(
            "id='self' aria-labelledby='self item'",
            "<title>Save</title><text id='item'>changes</text>"
        )
        #expect(title.accessibilityLabel == "Save changes")
    }

    @Test
    func directlyReferencedHiddenTextIsIncludedWithoutReadingCodeOrForeignContent() throws {
        let svg = try parse(
            "aria-labelledby='script code style secret foreign html off shown'",
            """
            <script id='script'>JavaScript <text id='code'>Nested</text></script>
            <style id='style'>.x {fill: red}<text id='secret'>CSS</text></style>
            <text id='foreign' xmlns='urn:other'>Wrong namespace</text>
            <foreignObject width='60' height='10'>
              <div xmlns='http://www.w3.org/1999/xhtml' id='html'>HTML</div>
            </foreignObject>
            <text id='off' display='none'>Full <tspan aria-hidden='true'>label</tspan></text>
            <text id='shown'>A<tspan aria-hidden='true'>Ignore</tspan><tspan aria-label='B'>C</tspan></text>
            """
        )
        #expect(svg.accessibilityLabel == "Full label AB")
    }

    @Test
    func countsSeparatorsAndUnicodeScalarsAcrossAllReferences() throws {
        let word = String(repeating: "雪", count: 4_094)
        let svg = try parse(
            "aria-labelledby='a b c' aria-describedby='b a'",
            "<title id='a'>\(word)</title><desc id='b'>☀☀</desc><text id='c'>Other</text>"
        )
        #expect(svg.accessibilityLabel == word + " ☀")
        #expect(svg.accessibilityDescription?.unicodeScalars.count == 4_096)
        let near = try parse("aria-labelledby='a b'", "<desc id='a'>\(word)A</desc><desc id='b'>C</desc>")
        #expect(near.accessibilityLabel == word + "A")
    }

    @Test
    func boundsIDListsAndDoesNotResolvePartialIDs() throws {
        let body = "<title>Original</title><text id='n'>New</text>"
        let tokens = String(repeating: "missing ", count: 64)
        let capped = try parse("aria-labelledby='\(tokens)n'", body)
        #expect(capped.accessibilityLabel == "Original")
        let bytes = String(repeating: " ", count: 16_383)
        let oversized = try parse("aria-labelledby='\(bytes)n-more'", body)
        #expect(oversized.accessibilityLabel == "Original")
    }

    @Test
    func nestedSpansAndRepeatedReferencesShareAWorkLimit() throws {
        let open = String(repeating: "<tspan>", count: 12)
        let close = String(repeating: "</tspan>", count: 12)
        let body = "<text id='name'>" + open + "A" + close + "B</text>"
        let svg = try parse("aria-labelledby='name name name'", body)
        #expect(svg.accessibilityLabel == "AB")

        let note = "<defs><desc id='note'>" + String(repeating: " ", count: 4_096) + "B</desc></defs>"
        var limits = SVGResourceLimits()
        limits.maxWork = 1_000
        let unnamed = try SVGResourceBudget.run(configuration: limits) {
            try parse("", note)
        }
        #expect(unnamed.accessibilityLabel == nil)
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 1_000)) {
            try SVGResourceBudget.run(configuration: limits) {
                try parse("aria-labelledby='note'", note)
            }
        }
    }

    @Test
    func chargesTheSharedBudgetForUniqueIDLookups() throws {
        var limits = SVGResourceLimits()
        limits.maxReferences = 1
        let body = "<text id='a'>One</text><text id='b'>Two</text>"
        let label = try SVGResourceBudget.run(configuration: limits) {
            try parse("aria-labelledby='a a a a'", body).accessibilityLabel
        }
        #expect(label == "One")
        #expect(throws: SVGResourceLimitError(resource: .references, limit: 1)) {
            try SVGResourceBudget.run(configuration: limits) {
                try parse("aria-labelledby='a' aria-describedby='b'", body)
            }
        }
    }
}
