// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct RendererRetainedCostTests {
    private typealias Command = RendererCommand<CGTypes>

    private func document(_ commands: [Command] = []) -> SVG {
        var svg = SVG(dom: DOM.SVG(width: 80, height: 60), options: .default)
        svg.commands = commands
        return svg
    }

    @Test
    func commandCapacityAndSharedPathStorageAreDistinctCosts() {
        let path = CGPath(rect: CGRect(x: 4, y: 12, width: 24, height: 29), transform: nil)
        let commands: [Command] = [.stroke(path), .setClip(path: path, rule: .winding), .fill(path, rule: .evenOdd)]
        let expected = MemoryLayout<SVG>.stride + commands.capacity * MemoryLayout<Command>.stride
        #expect(document(commands).retainedByteCost == expected + path.estimatedCost)
    }

    @Test(arguments: [true, false])
    func sharedGradientStorageCountsAllStopsOnce(translucent: Bool) {
        let stops: [LayerTree.Gradient.Stop] = [
            .init(offset: 0, color: .gray(white: 1, a: 1), opacity: 1),
            .init(offset: 0.3, color: .gray(white: 0.5, a: translucent ? 0.4 : 1), opacity: 1),
            .init(offset: 1, color: .gray(white: 0, a: 1), opacity: 1),
        ]
        let gradient = CGProvider().createGradient(from: LayerTree.Gradient(stops: stops))
        let commands: [Command] = [
            .drawLinearGradient(gradient, from: .zero, to: CGPoint(x: 80, y: 0)),
            .drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 20),
        ]
        let base = MemoryLayout<SVG>.stride + commands.capacity * MemoryLayout<Command>.stride
        let native = stops.count * 5 * MemoryLayout<CGFloat>.stride
        let source = translucent ? stops.capacity * MemoryLayout<LayerTree.Gradient.Stop>.stride : 0
        #expect(document(commands).retainedByteCost == base + native + source)
    }

    @Test
    func equalButSeparatelyAllocatedPathsBothCount() {
        let first = CGMutablePath()
        first.addRect(CGRect(x: 10, y: 15, width: 10, height: 10))
        let second = CGMutablePath()
        second.addPath(first)
        #expect(first == second)
        #expect(ObjectIdentifier(first) != ObjectIdentifier(second))
        let baseline = document([.stroke(first), .stroke(first)])
        let separate = document([.stroke(first), .stroke(second)])
        #expect(separate.retainedByteCost == baseline.retainedByteCost + second.estimatedCost)
    }

    @Test
    func sharedMaskPatternAndFilterImageContentsAreChargedOnce() throws {
        let context = try #require(
            CGContext(
                data: nil,
                width: 128,
                height: 32,
                bitsPerComponent: 8,
                bytesPerRow: 128,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        )
        let image = try #require(context.makeImage())
        let nested: [Command] = [.draw(image: image, in: .zero)]
        let pattern = CGTransformingPattern(bounds: .zero, contents: nested)
        let commands: [Command] = [
            .filterImage(primitive: 0, contents: nested), .setFillPattern(pattern), .clipToMask(nested),
            .draw(image: image, in: .zero),
        ]
        let expected = MemoryLayout<SVG>.stride + (commands.capacity + nested.capacity) * MemoryLayout<Command>.stride
        #expect(document(commands).retainedByteCost == expected + image.width * 4 * image.height)
    }

    @Test
    func filterStorageIncludesRetainedBitmapsAndCoefficientArrays() {
        let layer = LayerTree.Layer()
        let data = Data(repeating: 1, count: 4_096)
        layer.appendContents(.image(.init(bitmap: .png(data))))
        let table = [Float](repeating: 0.5, count: 256)
        let filter = LayerTree.FilterLayer(
            region: .init(x: 0, y: 0, width: 8, height: 12),
            effects: [.image(.init(layer: layer, isPixelated: false)), .componentTransfer(.init(r: .table(table)))]
        )
        let svg = document([.pushFilterLayer(filter), .popFilterLayer])
        let minimum = table.count * MemoryLayout<Float>.stride + data.count
        #expect(
            svg.retainedByteCost >= minimum + filter.primitives.count
                * MemoryLayout<LayerTree.FilterLayer.Primitive>.stride
        )
    }

    @Test
    func cacheRejectsAnOversizedReplacementAndClearsTheOldValue() {
        let url = URL(fileURLWithPath: "/\(UUID().uuidString).svg")
        let small = document([.pushState])
        let large = document([.setLineDash(phase: 0, lengths: Array(repeating: 1, count: 1024))])
        let cache = SVGGCache(totalCostLimit: small.retainedByteCost + url.absoluteString.utf8.count)
        cache.setSVG(small, for: url)
        #expect(cache.svg(fileURL: url) == small)
        cache.setSVG(large, for: url)
        #expect(cache.svg(fileURL: url) == nil)
    }

    @Test
    func cachedSourceBytesCountSeparatelyFromTheRenderedDocument() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).svg")
        let xml = "<svg width='80' height='60'><!--" + String(repeating: "x", count: 4096) + "--></svg>"
        try Data(xml.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let source = try SVGGCache.Source(fileURL: url, options: .default, viewport: nil)
        let svg = try SVG(parsing: source.data)
        let limit = svg.retainedByteCost + url.absoluteString.utf8.count + source.data.count
        let small = SVGGCache(totalCostLimit: limit - 1)
        small.setSVG(svg, for: url, source: source)
        #expect(small.svg(fileURL: url, matching: source) == nil)
        let fits = SVGGCache(totalCostLimit: limit)
        fits.setSVG(svg, for: url, source: source)
        #expect(fits.svg(fileURL: url, matching: source) == svg)
    }
}
#endif
