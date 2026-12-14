// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDraw
@testable import SwiftDrawDOM

#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct FilterTileTests {
    private func image(_ primitives: String) -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">
          <filter id="f" x="0" y="0" width="16" height="16" filterUnits="userSpaceOnUse">
            \(primitives)
          </filter>
          <rect width="16" height="16" fill="red" filter="url(#f)"/>
        </svg>
        """
    }

    private func filter(_ primitives: String) throws -> LayerTree.FilterLayer {
        let svg = try DOM.SVG.parse(xml: image(primitives))
        let layer = LayerTree.Builder(svg: svg).makeLayer()
        let generator = LayerTree.CommandGenerator(
            provider: LayerTreeProvider(),
            size: .init(16, 16),
            options: .default
        )
        let commands = generator.renderCommands(for: layer, colorConverter: .default)
        return try #require(
            commands.compactMap {
                if case .pushFilterLayer(let filter) = $0 { return filter }
                return nil
            }.first
        )
    }

    @Test(arguments: [false, true])
    func repeatsNamedResultInBothDirectionsClippedToOutput(mirrored: Bool) throws {
        let layer = try filter(
            """
            <feFlood flood-color="blue" x="5" y="6" width="4" height="3"/>
            <feOffset result="pattern" dx="2" dy="1"/>
            <feFlood flood-color="red"/>
            <feTile in="pattern" x="2" width="12"/>
            """
        )
        let output = try #require(layer.primitives.last)
        #expect(output.effect == .tile)
        #expect(output.inputs == [.primitive(1)])
        #expect(output.subregion == LayerTree.Rect(x: 2, y: 0, width: 12, height: 16))
        let transform = mirrored ? LayerTree.Transform.Matrix(a: -1, b: 0, c: 0, d: 1, tx: 16, ty: 0) : .identity
        let result = layer.evaluate(
            source: FilterBitmap(width: 16, height: 16),
            environment: .init(transform: transform, blur: { _, _, _ in })
        )
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { result.pixel(x: mirrored ? 15 - x : x, y: y) }
        #expect(pixel(3, 1) == [0, 0, 255, 255])
        #expect(pixel(4, 2) == [0, 0, 255, 255])
        #expect(pixel(7, 7) == [0, 0, 255, 255])
        #expect(pixel(12, 14) == [0, 0, 255, 255])
        #expect(pixel(3, 3) == [0, 0, 0, 0])
        #expect(pixel(5, 2) == [0, 0, 0, 0])
        #expect(pixel(0, 1) == [0, 0, 0, 0])
        #expect(pixel(15, 1) == [0, 0, 0, 0])
    }

    @Test
    func emptyInputIsTransparent() throws {
        let layer = try filter(#"<feFlood x="20" width="4"/><feTile/>"#)
        #expect(layer.primitives.last?.subregion == layer.region)
        let result = layer.evaluate(
            source: FilterBitmap(width: 16, height: 16, pixels: [UInt8](repeating: 255, count: 1024)),
            environment: .init(transform: .identity, blur: { _, _, _ in })
        )
        #expect(result.pixels.allSatisfy { $0 == 0 })
    }

    @Test
    func fractionalAndSkewedTilesRepeatInUserSpace() {
        var input = FilterBitmap(width: 10, height: 6)
        for i in 0..<60 {
            input.pixels[4 * i] = UInt8(i)
            input.pixels[4 * i + 3] = 255
        }
        let fractional = input.tiled(
            from: .init(x: 0.25, y: 0, width: 2.5, height: 1),
            transform: .identity
        )
        #expect((0..<10).map { fractional.pixel(x: $0, y: 4)[0] } == [0, 1, 2, 1, 2, 0, 1, 2, 1, 2])
        let skewed = input.tiled(
            from: .init(x: 1, y: 1, width: 2, height: 2),
            transform: .init(a: 1, b: 0, c: 1, d: 1, tx: 0, ty: 0)
        )
        #expect(skewed.pixel(x: 0, y: 0) == input.pixel(x: 4, y: 2))
        #expect(skewed.pixel(x: 8, y: 0) == input.pixel(x: 4, y: 2))
        #expect(skewed.pixel(x: 3, y: 1) == input.pixel(x: 3, y: 1))
    }

    @Test
    func tinyTileHasNoPixelsAndDoesNotEnumerateCopies() throws {
        let layer = try filter(#"<feFlood width="1e-20" height="1e-20"/><feTile/>"#)
        let result = layer.evaluate(
            source: FilterBitmap(width: 16, height: 16),
            environment: .init(transform: .identity, blur: { _, _, _ in })
        )
        #expect(result.pixels.allSatisfy { $0 == 0 })
    }

    @Test(
        arguments: [
            LayerTree.Transform.Matrix.identity,
            .init(a: -1, b: 0, c: 0, d: 1, tx: 40, ty: 0),
            .init(a: 0, b: 1, c: -1, d: 0, tx: 20, ty: 0),
            .init(a: 1, b: 0, c: 0.23, d: 1, tx: 0, ty: 0),
            .init(a: 0.8, b: 0.6, c: -0.6, d: 0.8, tx: 12, ty: 0),
        ] as [LayerTree.Transform.Matrix]
    )
    func fractionalPaintHasNoSpuriousSeams(_ matrix: LayerTree.Transform.Matrix) {
        let tile = LayerTree.Rect(x: 3, y: 5, width: 7.5, height: 6.5)
        let paint: [UInt8] = [24, 35, 96, 137]
        let expected = Array(repeating: paint, count: 40 * 20).flatMap { $0 }
        var source = FilterBitmap(width: 40, height: 20, pixels: expected)
        source.clip(to: tile, transform: matrix)
        let result = source.tiled(from: tile, transform: matrix)
        let missing = stride(from: 0, to: expected.count, by: 4).filter {
            result.pixels[$0...($0 + 3)] != expected[$0...($0 + 3)]
        }
        #expect(missing.isEmpty)
    }

    @Test
    func fractionalRepeatSharesCoverageWithoutRoundingThePeriod() {
        var input = FilterBitmap(width: 14, height: 1)
        input.pixels[2 * 4] = 255
        input.pixels[2 * 4 + 3] = 255
        let result = input.tiled(from: .init(x: 0, y: 0, width: 3.5, height: 1), transform: .identity)
        let values: [UInt8] = [0, 0, 255, 128, 0, 128, 255]
        #expect((0..<14).map { result.pixel(x: $0, y: 0)[0] } == values + values)
        #expect((0..<14).map { result.pixel(x: $0, y: 0)[3] } == values + values)
    }

    @Test
    func fractionalRepeatCopiesOnlyWholePhasesAcrossPartialRowsAndColumns() {
        var input = FilterBitmap(width: 29, height: 30)
        for y in 1...3 {
            for x in 2...5 {
                let index = 4 * (y * input.width + x)
                input.pixels[index] = UInt8(32 * y + x)
                input.pixels[index + 3] = 255
            }
        }
        let tile = LayerTree.Rect(x: 2, y: 1, width: 4.5, height: 3.25)
        let result = input.tiled(from: tile, transform: .identity)
        #expect(result.pixel(x: 2, y: 1) == [34, 0, 0, 255])
        #expect(result.pixel(x: 3, y: 2) == [67, 0, 0, 255])
        #expect(result.pixel(x: 11, y: 14) == [34, 0, 0, 255])
        #expect(result.pixel(x: 21, y: 28) == [67, 0, 0, 255])
        #expect(result.pixel(x: 28, y: 29) == result.pixel(x: 1, y: 3))
    }

    @Test
    func transformedInterpolationUsesABoundedWorkAllowance() throws {
        let input = FilterBitmap(width: 16, height: 16)
        let tile = LayerTree.Rect(x: 1, y: 2, width: 4, height: 4)
        let matrix = LayerTree.Transform.Matrix(a: 1, b: 0, c: 0.25, d: 1, tx: 0, ty: 0)
        var limits = SVG.Limits.untrusted
        // Interpolation adds twelve passes to the four reserved by the filter graph.
        limits.maxFilterWork = 12 * 16 * 16
        _ = try SVGExecution.run(limits: limits) { input.tiled(from: tile, transform: matrix) }
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 3071)) {
            _ = try SVGExecution.run(limits: limits) { input.tiled(from: tile, transform: matrix) }
        }
    }

    #if canImport(CoreGraphics)
    @Test
    func fractionalSamplingChargesItsExtraPixelWork() throws {
        let svg = try #require(SVG(xml: image(#"<feFlood flood-color="blue" width="4.5" height="4"/><feTile/>"#)))
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 9 * 16 * 16
        try context.draw(svg, limits: limits)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 2303)) {
            try context.draw(svg, limits: limits)
        }
    }

    @Test
    func includesOffscreenInputAndBoundsResources() throws {
        let svg = try #require(SVG(xml: image(#"<feFlood flood-color="blue" width="4" height="4"/><feTile/>"#)))
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        context.clip(to: CGRect(x: 12, y: 0, width: 4, height: 16))
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 5 * 16 * 16
        limits.maxSurfacePixels = 4 * 16 * 16
        try context.draw(svg, limits: limits)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 8 * context.bytesPerRow
        #expect(row[13 * 4 + 2] == 255)
        #expect(row[13 * 4 + 3] == 255)
        #expect(row[2 * 4 + 3] == 0)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 1279)) {
            try context.draw(svg, limits: limits)
        }
        limits.maxFilterWork += 1
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 1023)) {
            try context.draw(svg, limits: limits)
        }
    }
    #endif
}
