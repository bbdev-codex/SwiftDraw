// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct SVGLayerLimitsTests {
    private func commands(_ body: String, limits: SVG.Limits = .untrusted) throws -> Int {
        let xml = #"<svg width="64" height="64">\#(body)</svg>"#
        return try SVGExecution.run(limits: limits) {
            let document = try DOM.SVG.parse(data: Data(xml.utf8))
            let layer = LayerTree.Builder(svg: document).makeLayer()
            let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
            return generator.renderCommands(for: layer, colorConverter: .default).count
        }
    }

    @Test
    func referencesShareOneLimitAcrossSiblings() throws {
        let body = """
            <defs><rect id="a" width="2" height="2"/></defs>
            <use href="#a"/>
            <use href="#a" x="4"/>
            """
        var limits = SVG.Limits.untrusted
        limits.maxReferences = 2
        #expect(try commands(body, limits: limits) > 0)
        limits.maxReferences = 1
        #expect(throws: SVG.LimitError(resource: .references, limit: 1)) {
            _ = try commands(body, limits: limits)
        }
    }

    @Test
    func independentDepthAndReferenceCount() {
        let body = """
            <defs><rect id="a" width="2" height="2"/><g id="b"><use href="#a"/></g></defs>
            <use href="#b"/>
            """
        var limits = SVG.Limits.untrusted
        limits.maxReferenceDepth = 1
        #expect(throws: SVG.LimitError(resource: .referenceDepth, limit: 1)) {
            _ = try commands(body, limits: limits)
        }
    }

    @Test
    func layersIncludeTheRootAndExpandedGroups() throws {
        let body = #"<g><rect width="2" height="2"/></g>"#
        var limits = SVG.Limits.untrusted
        limits.maxLayers = 3
        #expect(try commands(body, limits: limits) > 0)
        limits.maxLayers = 2
        #expect(throws: SVG.LimitError(resource: .layers, limit: 2)) {
            _ = try commands(body, limits: limits)
        }
    }

    @Test
    func commandLimitIncludesLayerStateAndShapeCommandsOnce() throws {
        let body = #"<g opacity="0.5"><rect width="2" height="2"/></g>"#
        let count = try commands(body)
        #expect(count > 2)
        var limits = SVG.Limits.untrusted
        limits.maxCommands = count
        #expect(try commands(body, limits: limits) == count)
        limits.maxCommands = count - 1
        #expect(throws: SVG.LimitError(resource: .commands, limit: count - 1)) {
            _ = try commands(body, limits: limits)
        }
    }

    @Test
    func maskContentsAlsoCountTowardsCommands() throws {
        let body = """
            <mask id="m"><rect width="2" height="2" fill="white"/></mask>
            <rect mask="url(#m)" width="2" height="2"/>
            """
        let outerCount = try commands(body)
        var limits = SVG.Limits.untrusted
        limits.maxCommands = outerCount
        #expect(throws: SVG.LimitError(resource: .commands, limit: outerCount)) {
            _ = try commands(body, limits: limits)
        }
    }

    @Test
    func chargesReusedPathGeometryBeforeConversion() {
        let points = String(repeating: "L1 1", count: 100)
        let copies = String(repeating: ##"<use href="#shape"/>"##, count: 6)
        let body = #"<defs><path id="shape" d="M0 0\#(points)"/></defs>\#(copies)"#
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1_000
        #expect(throws: SVG.LimitError(resource: .work, limit: 1_000)) {
            _ = try commands(body, limits: limits)
        }
    }

    @Test
    func generatedGradientSamplesAreChargedBeforeConversion() throws {
        var gradient = LayerTree.Gradient(stops: [
            .init(offset: 0, color: LayerTree.Color(0, 0, 0), opacity: 1),
            .init(offset: 1, color: LayerTree.Color(255, 255, 255), opacity: 1),
        ])
        var limits = SVG.Limits.untrusted
        limits.maxWork = 16
        let ordinary = try SVGExecution.run(limits: limits) { gradient.resolved(using: .default) }
        #expect(ordinary.stops.count == 2)

        gradient.interpolation = .linearRGB
        #expect(throws: SVG.LimitError(resource: .work, limit: 16)) {
            try SVGExecution.run(limits: limits) {
                let resolved = gradient.resolved(using: .default)
                #expect(resolved.stops.isEmpty)
            }
        }
        let expanded = try SVGExecution.run(limits: .untrusted) { gradient.resolved(using: .default) }
        #expect(expanded.stops.count > 2)
    }

    @Test
    func unrelatedCyclesStillLeaveValidGraphicsIntact() throws {
        let body = """
            <defs><g id="cycle"><use href="#cycle"/></g></defs>
            <use href="#cycle"/>
            <rect width="4" height="4"/>
            """
        #expect(try commands(body) > 0)
    }
}
