// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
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

    @Test
    func nonFinitePathCoordinatesEndTheValidPrefix() throws {
        let source = #"<svg width="10" height="10"><path d="M0 0L1 1L1e200 1"/></svg>"#
        let svg = try parse(source)
        let path = try #require(svg.childElements.first as? DOM.Path)
        #expect(path.segments.count == 2)
    }
}
