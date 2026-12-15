// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDrawDOM
import Testing

struct SVGGeometryLimitsTests {
    private func parse(_ xml: String, limits: SVGResourceLimits = .untrusted) throws -> DOM.SVG {
        try SVGResourceBudget.run(configuration: limits) {
            try DOM.SVG.parse(data: Data(xml.utf8))
        }
    }

    @Test
    func chargesPathsAndPolylinesTogether() throws {
        let source = """
            <svg width="10" height="10">
                <path d="M0 0L1 1z"/>
                <polyline points="2 2 3 3"/>
            </svg>
            """
        var limits = SVGResourceLimits.untrusted
        limits.maxPathSegments = 5
        _ = try parse(source, limits: limits)
        limits.maxPathSegments = 4
        #expect(throws: SVGResourceLimitError(resource: .pathSegments, limit: 4)) {
            _ = try parse(source, limits: limits)
        }
    }

    @Test
    func ignoresTrailingArgumentsOfClosePath() throws {
        let source = #"<svg width="10" height="10"><path d="M0 0L1 1z 7"/></svg>"#
        let svg = try parse(source)
        let path = try #require(svg.childElements.first as? DOM.Path)
        #expect(path.segments.count == 3)
        #expect(path.segments.last == .close)
    }

    @Test
    func chargesFractionalDimensionAfterAspectRatioResolution() throws {
        var limits = SVGResourceLimits.untrusted
        limits.maxDimension = 10
        _ = try parse(#"<svg width="5" viewBox="0 0 2 4"/>"#, limits: limits)
        #expect(throws: SVGResourceLimitError(resource: .dimension, limit: 10)) {
            _ = try parse(#"<svg width="5.1" viewBox="0 0 2 4"/>"#, limits: limits)
        }
    }

    @Test
    func protectsSelectorRecursionEvenWhenSyntaxErrorsAreTolerated() {
        var limits = SVGResourceLimits.untrusted
        limits.maxSelectorDepth = 2
        #expect(throws: SVGResourceLimitError(resource: .selectorDepth, limit: 2)) {
            _ = try parse(
                #"<svg width="1" height="1"><style>svg > g > rect {fill: red}</style><g><rect/></g></svg>"#,
                limits: limits
            )
        }
    }

    @Test
    func accountsForStyleRulesExpandedFromSelectorLists() {
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 1_000
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 1_000)) {
            _ = try parse(
                #"<svg width="1" height="1"><style>path, rect, circle {fill: red}</style></svg>"#,
                limits: limits
            )
        }
    }

    @Test(arguments: ["", ", -1"])
    func boundsDashListsEvenWhenARejectedSuffixWouldDiscardThem(_ suffix: String) throws {
        let list = String(repeating: "1em,2 ", count: 96) + suffix
        let source = #"<svg width="8" height="8"><g stroke-dasharray="\#(list)"/></svg>"#
        let svg = try parse(source)
        let group = try #require(svg.childElements.first)
        #expect(group.attributes.strokeDashArray?.count == (suffix.isEmpty ? 192 : nil))
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 512
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 512)) {
            _ = try parse(source, limits: limits)
        }
    }

    @Test(arguments: ["fill:red;", "malformed;", ";", " "])
    func boundsInlineStylesDuringTheInitialAttributePass(_ repeated: String) throws {
        let text = String(repeating: repeated, count: 4096) + "fill:green"
        let parser = DOMXMLParser()
        let attributes = try SVGResourceBudget.run(configuration: .untrusted) {
            try parser.parseStyleAttributes(text)
        }
        #expect(attributes == ["fill": "green"])
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 128
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 128)) {
            try SVGResourceBudget.run(configuration: limits) {
                _ = try parser.parseStyleAttributes(text)
            }
        }
    }

    @Test
    func chargesEachDeclarationBeforeRetainingItsValue() throws {
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 128
        let parser = DOMXMLParser()
        let ordinary = try SVGResourceBudget.run(configuration: limits) {
            try parser.parseStyleAttributes("fill:red; stroke:none")
        }
        #expect(ordinary == ["fill": "red", "stroke": "none"])
        let text = String(repeating: "x:1;", count: 32)
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 128)) {
            try SVGResourceBudget.run(configuration: limits) {
                _ = try parser.parseStyleAttributes(text)
            }
        }
    }

    @Test
    func theAttributePassKeepsDelimitersInsideCSSValues() throws {
        let attributes = try DOMXMLParser().parseStyleAttributes("width:8; font-family:'A;B';fill:url(#logo;1)")
        #expect(attributes == ["width": "8", "font-family": "'A;B'", "fill": "url(#logo;1)"])
        let document = try parse(
            """
            <svg width="160" height="80">
              <rect width="152" height="72" style="--note:'row; width:4; end'; fill:#e0f4f2"/>
            </svg>
            """
        )
        let panel = try #require(document.childElements.first as? DOM.Rect)
        #expect(panel.width == 152)
        #expect(panel.height == 72)
    }

    @Test
    func nonFinitePathCoordinatesEndTheValidPrefix() throws {
        let source = #"<svg width="10" height="10"><path d="M0 0L1 1L1e200 1"/></svg>"#
        let svg = try parse(source)
        let path = try #require(svg.childElements.first as? DOM.Path)
        #expect(path.segments.count == 2)
    }
}
