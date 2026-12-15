// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@testable import SwiftDraw

struct LayerTreeShapeRenderingTests {
    private let grid = """
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="8" shape-rendering="crispEdges">
          <rect width="16" height="8" fill="red"/>
          <rect width="7.5" height="8" fill="lime"/>
          <rect x="7.5" width="8.5" height="8" fill="lime"/>
        </svg>
        """

    @Test
    func swiftCodeKeepsTheHintLocalToEachShape() throws {
        let xml = """
            <svg width="16" height="8">
              <path style="shape-rendering:crispEdges" d="M0 0V8H8V0Z"/>
              <rect x="9.5" width="4" height="8"/>
            </svg>
            """
        let code = try CGTextRenderer.render(data: Data(xml.utf8), options: .default, api: .uiKit, precision: 2)
        let parts = code.components(separatedBy: "ctx.setShouldAntialias(false)")
        try #require(parts.count == 2)
        #expect(parts[0].contains("ctx.saveGState()"))
        #expect(parts[1].contains("ctx.restoreGState()"))
    }

    @Test
    func strokeAndFillRetainTheHintWhenASeparateMarkerPaintsBetweenThem() throws {
        let xml = """
            <svg width="16" height="8">
              <defs>
                <marker id="m" markerWidth="2" markerHeight="2">
                  <circle cx="1" cy="1" r="1"/>
                </marker>
              </defs>
              <path shape-rendering="crispEdges" d="M0 0V8H8V0Z" fill="red" stroke="black"
                    marker-end="url(#m)" paint-order="stroke markers fill"/>
            </svg>
            """
        let svg = try DOM.SVG.parse(xml: xml)
        let renderer = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        let layer = LayerTree.Builder(svg: svg).makeDocumentLayer()
        let commands = renderer.renderCommands(for: layer, colorConverter: .default)
        var states = [false]
        var paints = [Bool]()
        for command in commands {
            switch command {
            case .pushState: states.append(try #require(states.last as Bool?))
            case .popState: _ = states.popLast()
            case .disableAntialiasing: states[states.count - 1] = true
            case .fill, .stroke: paints.append(try #require(states.last as Bool?))
            default: break
            }
        }
        #expect(paints == [true, false, true])
        #expect(states == [false])
        #expect(!renderer.prefersCrispEdges)
    }

    @Test(
        arguments: [
            ("auto", false), ("optimizeSpeed", false), ("geometricPrecision", false),
            ("inherit", true), ("unset", true), ("initial", false), ("crispedges", true),
        ]
    )
    func onlyTheCrispHintDisablesAntialiasing(_ hint: String, _ sharp: Bool) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="16" height="8" shape-rendering="crispEdges">
                  <g shape-rendering="auto" style="shape-rendering: \(hint)">
                    <line x1="0" y1="4" x2="16" y2="4" stroke="red"/>
                  </g>
                </svg>
                """
        )
        let renderer = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        let layer = LayerTree.Builder(svg: svg).makeDocumentLayer()
        let commands = renderer.renderCommands(for: layer, colorConverter: .default)
        #expect(
            commands.contains {
                if case .disableAntialiasing = $0 { return true }
                return false
            } == sharp
        )
        #expect(renderer.prefersCrispEdges == sharp)
    }

    @Test(
        arguments: [
            (#"<rect width="8" height="8"/>"#, true),
            (#"<rect width="8" height="8" fill-opacity="0.5"/>"#, false),
            (#"<rect width="8" height="8" opacity="0.5"/>"#, false),
            (#"<rect width="8" height="8" fill="rgba(0,0,0,0.5)"/>"#, false),
            (#"<line x1="0" y1="4" x2="8" y2="4" stroke="red" stroke-opacity="0.5"/>"#, false),
            (#"<line x1="0" y1="4" x2="8" y2="4" stroke="red" stroke-linecap="round"/>"#, false),
            (#"<g opacity="0.5"><rect width="8" height="8"/></g>"#, true),
            (#"<rect width="8" height="8" rx="3"/>"#, false),
            (#"<circle cx="12" cy="12" r="9.5"/>"#, false),
            (#"<path d="M2.5 12A9.5 9.5 0 1 1 21.5 12A9.5 9.5 0 1 1 2.5 12Z"/>"#, false),
            (#"<path d="M0 0L8 8L8 0Z"/>"#, false),
            (#"<line x1="0" y1="0" x2="16" y2="8" stroke="red"/>"#, false),
            (#"<path d="M0 0V10H10"/>"#, false),
            (#"<path d="M0 0V10H10M1 1H3V3H1Z"/>"#, false),
            (#"<path d="M0 0V10H10" stroke="green" fill="none"/>"#, true),
            (#"<path d="M0 0V10H10Z" stroke="green" fill="none"/>"#, false),
            (#"<polyline points="0,0 8,0 8,8" stroke="red" fill="none"/>"#, true),
            (#"<polygon points="0,0 8,0 8,8"/>"#, false),
            (#"<polygon points="0,0 8,0 8,8 0,8"/>"#, true),
            (#"<g transform="rotate(25 12 12)"><g><rect width="8" height="8"/></g></g>"#, false),
            (#"<g transform="rotate(90 12 12)"><rect width="8" height="8"/></g>"#, true),
            (#"<g transform="skewX(25)"><rect width="8" height="8"/></g>"#, false),
            (#"<g transform="translate(1 2) scale(1.5)"><rect width="8" height="8"/></g>"#, true),
        ] as [(String, Bool)]
    )
    func sharpensOnlyEdgesThatFollowTheGrid(_ body: String, _ sharp: Bool) throws {
        let svg = try DOM.SVG.parse(
            xml: #"<svg width="24" height="24" shape-rendering="crispEdges">\#(body)</svg>"#
        )
        let renderer = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        let layer = LayerTree.Builder(svg: svg).makeDocumentLayer()
        let commands = renderer.renderCommands(for: layer, colorConverter: .default)
        #expect(
            commands.contains {
                if case .disableAntialiasing = $0 { return true }
                return false
            } == sharp
        )
        #expect(renderer.prefersCrispEdges == sharp)
    }

    #if canImport(CoreGraphics)
    @Test(
        arguments: [
            (#"<circle cx="12" cy="12" r="9.5"/>"#, 283.53),
            (#"<line x1="2.5" y1="3.2" x2="21.5" y2="18.3" stroke="black"/>"#, 24.27),
            (#"<rect x="4.25" y="4.25" width="15.5" height="15.5" transform="rotate(25 12 12)"/>"#, 240.25),
        ] as [(String, Double)]
    )
    func smallCurvesAndObliqueEdgesKeepTheirArea(_ body: String, _ area: Double) throws {
        let xml = #"<svg width="24" height="24" shape-rendering="crispEdges">\#(body)</svg>"#
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let context = try #require(
            CGContext(
                data: nil,
                width: 24,
                height: 24,
                bitsPerComponent: 8,
                bytesPerRow: 96,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        defer { withExtendedLifetime(context) {} }
        try context.draw(svg, limits: .untrusted)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let alpha = (0..<576).map { Int(pixels[$0 * 4 + 3]) }
        #expect(alpha.contains { (1...254).contains($0) })
        let measured = Double(alpha.reduce(0, +)) / 255
        #expect(measured.isApproximately(area, tolerance: max(1, area * 0.02)))
    }

    @Test
    func aShapeHintOnAnAncestorNeverDisablesSmoothingForTextOutlines() throws {
        let xml = """
            <svg width="64" height="32" shape-rendering="crispEdges">
              <text x="1" y="18" text-decoration="underline">type</text>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        #expect(!svg.commands.isEmpty)
        for command in svg.commands {
            if case .disableAntialiasing = command {
                Issue.record("A glyph outline or text decoration inherited shape-rendering.")
            }
        }
        #expect(!svg.prefersCrispEdges)
    }

    @Test(
        arguments: [
            ("", true),
            (#"<text x="2" y="7" font-size="6">A</text>"#, false),
            (#"<circle cx="2" cy="2" r="1" shape-rendering="auto"/>"#, false),
            (#"<rect width="2" height="2" display="none" shape-rendering="auto"/>"#, true),
            (#"<path d="M2 0H7V4H2Z"/>"#, true),
            (#"<path d="M2 0L7 4L3 4Z"/>"#, false),
        ]
    )
    func thePlaybackHintRequiresUnmixedShapes(_ addition: String, _ expected: Bool) throws {
        let xml = grid.replacingOccurrences(of: "</svg>", with: addition + "</svg>")
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        #expect(svg.prefersCrispEdges == expected)
    }

    private func draw(_ xml: String) throws -> CGContext {
        let svg = try #require(SVG(xml: xml))
        let context = try #require(
            CGContext(
                data: nil,
                width: 16,
                height: 8,
                bitsPerComponent: 8,
                bytesPerRow: 64,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        try context.draw(svg, limits: .untrusted)
        return context
    }

    @Test
    func adjacentCellsDoNotShowTheBackgroundThroughTheirSharedEdge() throws {
        let context = try draw(grid)
        defer { withExtendedLifetime(context) {} }
        let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        #expect((0..<16).allSatisfy { data[$0 * 4] == 0 && data[$0 * 4 + 1] == 255 && data[$0 * 4 + 3] == 255 })
    }

    @Test(arguments: ["fill-opacity", "opacity"])
    func individuallyTranslucentCellsNeverDoublePaintTheirSharedEdge(_ attribute: String) throws {
        let xml = """
            <svg width="16" height="8" shape-rendering="crispEdges">
              <rect width="7.5" height="8" \(attribute)="0.5"/>
              <rect x="7.5" width="8.5" height="8" \(attribute)="0.5"/>
            </svg>
            """
        let context = try draw(xml)
        defer { withExtendedLifetime(context) {} }
        let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let alpha = (0..<16).map { Int(data[$0 * 4 + 3]) }
        #expect((127...128).contains(alpha[0]))
        #expect((110...128).contains(alpha[7]))
        #expect(alpha[7] <= alpha[0])
    }

    @Test
    func anInstanceInheritsTheHintAndRestoresTheDefaultAfterDrawing() throws {
        let context = try draw(
            """
            <svg xmlns="http://www.w3.org/2000/svg" width="16" height="8">
              <defs><rect id="cell" x=".25" width="3" height="8"/></defs>
              <style>.sharp { shape-rendering: crispEdges; }</style>
              <g class="sharp">
                <use href="#cell"/>
                <use href="#cell" x="4" shape-rendering="auto"/>
                <use href="#cell" x="8" style="shape-rendering: inherit"/>
              </g>
              <use href="#cell" x="12"/>
            </svg>
            """
        )
        defer { withExtendedLifetime(context) {} }
        let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let alpha = [0, 4, 8, 12].map { data[$0 * 4 + 3] }
        #expect(alpha[0] == 255 && alpha[2] == 255)
        #expect((1...254).contains(alpha[1]))
        #expect(alpha[1] == alpha[3])
    }
    #endif
}
