// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct LayerTreeSingleFillTests {
    private typealias Command = RendererCommand<LayerTreeTypes>

    private func commands(_ attributes: String, converter: any ColorConverter = .default) throws -> [Command] {
        let xml = """
            <svg width="24" height="24">
              <defs>
                <linearGradient id="p"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient>
                <clipPath id="c"><circle cx="12" cy="12" r="9"/></clipPath>
                <filter id="f"><feGaussianBlur stdDeviation="1"/></filter>
              </defs>
              <rect width="11.5" height="24" opacity=".5" \(attributes)/>
            </svg>
            """
        let layer = LayerTree.Builder(svg: try DOM.SVG.parse(xml: xml)).makeDocumentLayer()
        let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        let generated = generator.renderCommands(for: layer, colorConverter: converter)
        return LayerTree.CommandOptimizer<LayerTreeTypes>().optimizeCommands(generated)
    }

    @Test(arguments: ["", "fill-opacity='.5'", "transform='translate(1,2)'"])
    func aSingleFillUsesTheEnclosingAlpha(_ attributes: String) throws {
        let sequence = try commands(attributes).compactMap { command -> String? in
            switch command {
            case .pushState: return "save"
            case .setAlpha: return "alpha"
            case .beginSingleFill: return "begin"
            case .fill: return "fill"
            case .endSingleFill: return "end"
            case .popState: return "restore"
            case .pushTransparencyLayer, .popTransparencyLayer: return "unexpected group"
            default: return nil
            }
        }
        #expect(sequence == ["save", "alpha", "begin", "fill", "end", "restore"])
    }

    @Test(
        arguments: [
            "stroke='blue'", "fill='url(#p)'", "clip-path='url(#c)'", "filter='url(#f)'",
            "style='mix-blend-mode:multiply'", "style='isolation:isolate'",
        ]
    )
    func otherCompositingStillUsesAGroup(_ attributes: String) throws {
        try checkGroup(commands(attributes))
    }

    @Test
    func maskConversionStillUsesAGroup() throws {
        try checkGroup(commands("", converter: .luminance))
        try checkGroup(commands("", converter: .linearLuminance))
        try checkGroup(commands("", converter: .alpha))
    }

    private func checkGroup(_ stream: [Command]) {
        #expect(stream.contains { if case .pushTransparencyLayer = $0 { return true } else { return false } })
        #expect(stream.contains { if case .popTransparencyLayer = $0 { return true } else { return false } })
        #expect(!stream.contains { if case .beginSingleFill = $0 { return true } else { return false } })
        #expect(!stream.contains { if case .endSingleFill = $0 { return true } else { return false } })
    }
}
