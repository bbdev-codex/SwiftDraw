// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

@testable import SwiftDrawDOM
import Testing

struct ParserXMLVariableLimitTests {
    private func parse(_ body: String, work: Int = 8_000_000) throws -> DOM.SVG {
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = work
        return try SVGResourceBudget.run(configuration: limits) {
            try DOM.SVG.parse(xml: "<svg width='128' height='64'>\(body)</svg>")
        }
    }

    @Test
    func deepAliasChainsAndFallbacksUseWorkInsteadOfTheCallStack() throws {
        let aliases = (1...1024).map { "--v\($0):var(--v\($0 - 1));" }.joined()
        let nested = String(repeating: "var(--absent,", count: 1024) + "blue" + String(repeating: ")", count: 1024)
        let svg = try parse(
            """
            <style>
              :root { --v0:red; \(aliases) }
              rect { fill: var(--v1024); stroke: \(nested) }
            </style>
            <rect width="10" height="8"/>
            """
        )
        let rect = try #require(svg.childElements.first)
        let attributes = DOM.presentationAttributes(for: rect, styles: svg.styles)
        #expect(attributes.fill == .color(.keyword(.red)))
        #expect(attributes.stroke == .color(.keyword(.blue)))
    }

    @Test
    func expansionIsChargedBeforeTheGeneratedValueIsAppended() throws {
        let definitions = (1...30).map { "--v\($0):var(--v\($0 - 1)) var(--v\($0 - 1));" }.joined()
        let source = """
            <style>:root { --v0:1px; \(definitions) } rect { stroke-dasharray:var(--v30) }</style>
            <rect width="10" height="10"/>
            """
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 100_000)) {
            _ = try parse(source, work: 100_000)
        }
    }

    @Test
    func repeatedDiagramTilesReuseOneComputedStyleWithinTheScope() throws {
        let elements = String(repeating: "<rect class='tile' width='8' height='6'/>", count: 2048)
        let document = try parse(
            """
            <style>
              :root { --fill:#176d98; --line:#b84526; --width:2px }
              .tile { fill:var(--fill); stroke:var(--line); stroke-width:var(--width) }
            </style>
            \(elements)
            """,
            work: 600_000
        )
        #expect(document.childElements.count == 2048)
        #expect(
            document.childElements.allSatisfy { element in
                let attributes = DOM.presentationAttributes(for: element, styles: document.styles)
                return attributes.fill == .color(.hex(23, 109, 152)) && attributes.stroke == .color(.hex(184, 69, 38))
                    && attributes.strokeWidth == .absolute(2)
            }
        )
    }

    @Test
    func eachMatchedDeclarationPaysForItsSubstitutedBytes() throws {
        let value = String(repeating: "x", count: 8192)
        let repeated = String(repeating: "<rect width='2' height='2'/>", count: 40)
        // The property still takes expansion work even though the value is not a color.
        let source = "<style>:root { --tone:\(value) } rect { fill: var(--tone) }</style>\(repeated)"
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 100_000)) {
            _ = try parse(source, work: 100_000)
        }
    }

    @Test
    func aRepeatedRuleChargesGeometryEvenWhenItTargetsTheWrongShape() throws {
        let unsupported = String(repeating: "cx:4px;", count: 1000)
        let repeated = String(repeating: "<rect width='2' height='2'/>", count: 100)
        let source = "<style>rect { \(unsupported) }</style>\(repeated)"
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 200_000)) {
            _ = try parse(source, work: 200_000)
        }
    }

    @Test
    func aCachedRuleStillAccountsForLargeDiscardedDeclarations() throws {
        let unused = String(repeating: "x", count: 8192)
        let repeated = String(repeating: "<rect width='2' height='2'/>", count: 40)
        let source = "<style>:root { --ink:red } rect { fill:var(--ink,\(unused)) }</style>\(repeated)"
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 100_000)) {
            _ = try parse(source, work: 100_000)
        }
    }

    @Test
    func expandedLabelStylesRemainBoundedPerForeignObject() throws {
        let family = String(repeating: "A", count: 8192)
        let spans = String(repeating: "<span>x</span>", count: 34)
        let svg = try parse(
            """
            <style>:root { --label:'\(family)' } span { font-family:var(--label) }</style>
            <foreignObject width="100" height="48">
                <div xmlns="http://www.w3.org/1999/xhtml">\(spans)</div>
            </foreignObject>
            <foreignObject width="100" height="48">
                <div xmlns="http://www.w3.org/1999/xhtml"><span>ok</span></div>
            </foreignObject>
            """
        )
        let oversized = try #require(svg.childElements.first as? DOM.ForeignObject)
        #expect(oversized.unsupportedReason == "label exceeds the style limit")
        #expect(oversized.content == nil)
        let small = try #require(svg.childElements.last as? DOM.ForeignObject)
        #expect(small.unsupportedReason == nil)
        #expect(small.content != nil)
    }

    @Test
    func thousandsOfReferencesInAnUntakenFallbackAreBounded() throws {
        let references = String(repeating: "var(--shade) ", count: 5000)
        let source = """
            <style>:root { --shade:red; --ink:var(--shade, \(references)) } rect { fill:var(--ink) }</style>
            <rect width="2" height="2"/>
            """
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 100_000)) {
            _ = try parse(source, work: 100_000)
        }
    }
}
