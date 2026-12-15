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
    func crispShapeChargesItsScopedAntialiasingCommands() throws {
        let body = #"<rect width="2" height="2"/>"#
        let sharp = #"<g shape-rendering="crispEdges">\#(body)</g>"#
        let count = try commands(body)
        #expect(try commands(sharp) == count + 3)
        var limits = SVG.Limits.untrusted
        limits.maxCommands = count + 2
        #expect(throws: SVG.LimitError(resource: .commands, limit: count + 2)) {
            _ = try commands(sharp, limits: limits)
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

    @Test(arguments: ["style", "use"])
    func reusedDashDeclarationsCostWorkEvenOnFillOnlyShapes(_ source: String) throws {
        let list = String(repeating: "1em 2 ", count: 32)
        let rect = #"<rect width="8" height="8"/>"#
        func build(_ body: String, work: Int) throws -> LayerTree.Layer {
            let xml = #"<svg width="8" height="8">\#(body)</svg>"#
            let document = try DOM.SVG.parse(data: Data(xml.utf8))
            var limits = SVG.Limits.untrusted
            limits.maxWork = work
            return try SVGExecution.run(limits: limits) { LayerTree.Builder(svg: document).makeLayer() }
        }
        let inherited = #"<g stroke-dasharray="\#(list)">\#(String(repeating: rect, count: 24))</g>"#
        #expect(try !build(inherited, work: 1_024).contents.isEmpty)
        let body =
            source == "style"
            ? "<style>rect { stroke-dasharray:\(list) }</style>" + String(repeating: rect, count: 24)
            : #"<defs><g id="base" stroke-dasharray="\#(list)">\#(rect)</g></defs>"#
                + String(repeating: "<use href='#base'/>", count: 24)
        #expect(try !build(body, work: 20_000).contents.isEmpty)
        #expect(throws: SVG.LimitError(resource: .work, limit: 1_024)) {
            _ = try build(body, work: 1_024)
        }
    }

    enum MarkerContent: CaseIterable {
        case path, polygon, clip, pattern, dash

        func layer(placements: Int, complex: Bool) throws -> LayerTree.Layer {
            let points = String(repeating: "1 1 2 1 2 2 1 2 ", count: complex ? 64 : 1)
            let path = #"<path d="M0 0 L\#(points)Z"/>"#
            let content: String
            switch self {
            case .path:
                content = path
            case .polygon:
                content = #"<polygon points="\#(points)"/>"#
            case .clip:
                content = #"<rect width="3" height="3" clip-path="url(#clip)"/>"#
            case .pattern:
                content = #"<rect width="3" height="3" fill="url(#tile)"/>"#
            case .dash:
                let dash = complex ? "0.03125" : "1"
                content = #"<line x2="8" stroke="red" stroke-dasharray="\#(dash)"/>"#
            }
            let vertices = (1...placements).map { "L\($0) 2" }.joined()
            let xml = """
                <svg width="64" height="64">
                    <defs>
                        <clipPath id="clip" transform="translate(1)">\(path)</clipPath>
                        <pattern id="tile" patternUnits="userSpaceOnUse" width="3" height="3">\(path)</pattern>
                        <marker id="tip" overflow="visible">\(content)</marker>
                    </defs>
                    <path d="M0 2\(vertices)L60 2" marker-mid="url(#tip)"/>
                </svg>
                """
            let document = try DOM.SVG.parse(data: Data(xml.utf8))
            return LayerTree.Builder(svg: document).makeLayer()
        }
    }

    @Test
    func symbolExportChargesSharedMarkerGeometryForEachPlacement() throws {
        let single = try MarkerContent.path.layer(placements: 1, complex: true)
        let simple = try MarkerContent.path.layer(placements: 16, complex: false)
        let repeated = try MarkerContent.path.layer(placements: 16, complex: true)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1_500
        let one = try SVGExecution.run(limits: limits) { SFSymbolRenderer.getSymbolPaths(for: single) }
        let many = try SVGExecution.run(limits: limits) { SFSymbolRenderer.getSymbolPaths(for: simple) }
        #expect(many.count == one.count + 15)
        #expect(throws: SVG.LimitError(resource: .work, limit: 1_500)) {
            try SVGExecution.run(limits: limits) { SFSymbolRenderer.getSymbolPaths(for: repeated) }
        }
        limits.maxWork = SVG.Limits.untrusted.maxWork
        limits.maxPathSegments = 1_500
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 1_500)) {
            try SVGExecution.run(limits: limits) { SFSymbolRenderer.getSymbolPaths(for: repeated) }
        }
        let full = try SVGExecution.run(limits: .untrusted) { SFSymbolRenderer.getSymbolPaths(for: repeated) }
        #expect(full.count == many.count)
    }

    @Test(arguments: MarkerContent.allCases)
    func cachedMarkerGeometryIsChargedAtEachPlacement(_ content: MarkerContent) throws {
        func render(_ layer: LayerTree.Layer, work: Int) throws -> Int {
            var limits = SVG.Limits.untrusted
            limits.maxWork = work
            return try SVGExecution.run(limits: limits) {
                let generator = LayerTree.CommandGenerator(
                    provider: LayerTreeProvider(),
                    size: .zero,
                    options: .default
                )
                return generator.renderCommands(for: layer, colorConverter: .default).count
            }
        }

        // Build the tree outside the budget to isolate command generation from parsing.
        let one = try content.layer(placements: 1, complex: true)
        let simple = try content.layer(placements: 16, complex: false)
        let repeated = try content.layer(placements: 16, complex: true)
        let count = try render(one, work: 1_500)
        #expect(count > 0)
        #expect(try render(simple, work: 1_500) > count)
        #expect(try render(repeated, work: 50_000) > count)
        #expect(throws: SVG.LimitError(resource: .work, limit: 1_500)) {
            _ = try render(repeated, work: 1_500)
        }
    }

    @Test
    func filterBoundsChargeRepeatedPathsAndKeepTransformedExtrema() throws {
        let one = try MarkerContent.path.layer(placements: 1, complex: true)
        let repeated = try MarkerContent.path.layer(placements: 16, complex: true)
        let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1_500
        let first = try SVGExecution.run(limits: limits) { generator.makeBounds(for: one) }
        #expect(first == LayerTree.Rect(x: 0, y: 2, width: 60, height: 2))
        #expect(throws: SVG.LimitError(resource: .work, limit: 1_500)) {
            _ = try SVGExecution.run(limits: limits) { generator.makeBounds(for: repeated) }
        }
        #expect(generator.makeBounds(for: repeated) == first)
    }

    @Test
    func sharedVectorClipsBoundTheNumberOfRetainedMembers() throws {
        let members = (0..<32).map { #"<rect x="\#(2 * $0)" width="1" height="4"/>"# }.joined()
        let xml = #"<svg width="64" height="64"><clipPath id="clip">\#(members)</clipPath></svg>"#
        let document = try DOM.SVG.parse(data: Data(xml.utf8))
        let builder = LayerTree.Builder(svg: document)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1_000
        let clip = try SVGExecution.run(limits: limits) { builder.makeClip(id: "clip", bounds: { nil }) }
        guard case .shapes(let shapes, _) = clip else {
            Issue.record("Separated rectangles should use a vector clip")
            return
        }
        #expect(shapes.count == 32)
        #expect(throws: SVG.LimitError(resource: .work, limit: 1_000)) {
            try SVGExecution.run(limits: limits) {
                _ = builder.makeClip(id: "clip", bounds: { nil })
                _ = builder.makeClip(id: "clip", bounds: { nil })
            }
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
    func sharedPatternCyclesAlsoChargeRejectedEdges() throws {
        func rejectedReferences(siblings: Int, work: Int) throws -> Int {
            let shape = #"<rect width="1" height="1" fill="url(#loop)"/>"#
            let references = String(repeating: shape, count: 64)
            let patterns = (0..<siblings).map { #"<pattern id="p\#($0)">\#(shape)</pattern>"# }.joined()
            let xml = """
                <svg width="32" height="32">
                    <defs><pattern id="loop">\(references)</pattern>\(patterns)</defs>
                </svg>
                """
            let document = try DOM.SVG.parse(data: Data(xml.utf8))
            let builder = LayerTree.Builder(svg: document)
            var limits = SVG.Limits.untrusted
            limits.maxWork = work
            return try SVGExecution.run(limits: limits) { builder.makeInvalidReferences().count }
        }

        #expect(try rejectedReferences(siblings: 1, work: 10_000) == 64)
        #expect(try rejectedReferences(siblings: 64, work: 100_000) == 64)
        #expect(throws: SVG.LimitError(resource: .work, limit: 10_000)) {
            _ = try rejectedReferences(siblings: 64, work: 10_000)
        }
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
