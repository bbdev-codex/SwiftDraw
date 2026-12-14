// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDraw
@testable import SwiftDrawDOM

#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct FilterDisplacementTests {
    private func image(_ primitives: String, units: String = "userSpaceOnUse") -> String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">
          <filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" primitiveUnits="\(units)">
            \(primitives)
          </filter>
          <rect x="2" y="3" width="10" height="8" fill="green" filter="url(#f)"/>
        </svg>
        """
    }

    private func filter(_ xml: String) throws -> LayerTree.FilterLayer {
        let svg = try DOM.SVG.parse(xml: xml)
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

    private func flood(_ opacity: String, scale: String = "4") -> String {
        """
        <feFlood flood-color="red" flood-opacity="\(opacity)" result="map"/>
        <feDisplacementMap in="SourceGraphic" in2="map" scale="\(scale)" xChannelSelector="R" yChannelSelector="G"/>
        """
    }

    @Test(arguments: ["1", "0.5", "0.125"])
    func redMapMovesContentToTheLowerLeftRegardlessOfOpacity(_ opacity: String) throws {
        let layer = try filter(image(flood(opacity)))
        #expect(layer.primitives.last?.effect == .displacementMap(scale: .init(4, 4), x: .red, y: .green))
        #expect(layer.primitives.last?.inputs == [.sourceGraphic, .primitive(0)])
        var input = FilterBitmap(width: 16, height: 16)
        let offset = 4 * (5 * 16 + 9)
        input.pixels[offset + 1] = 128
        input.pixels[offset + 3] = 255
        let output = layer.evaluate(source: input, environment: .init(transform: .identity, blur: { _, _, _ in }))
        #expect(output.pixel(x: 7, y: 7) == [0, 128, 0, 255])
        #expect(output.pixel(x: 9, y: 5) == [0, 0, 0, 0])
    }

    @Test
    func negativeScaleInBoundingBoxUnitsUsesEachAxis() throws {
        let layer = try filter(image(flood("1", scale: "-0.5"), units: "objectBoundingBox"))
        #expect(layer.primitives.last?.effect == .displacementMap(scale: .init(-5, -4), x: .red, y: .green))
    }

    @Test(arguments: ["A", "G"])
    func alphaOnlyMapCanSkipColourProcessingButAnRgbChannelCannot(_ channel: String) throws {
        let layer = try filter(
            image(
                """
                <feGaussianBlur stdDeviation="2" result="map"/>
                <feDisplacementMap in="SourceGraphic" in2="map" scale="4" yChannelSelector="\(channel)"/>
                """
            )
        )
        var requests = [Bool]()
        let environment = LayerTree.FilterLayer.Environment(
            transform: .identity,
            blur: { _, _, _ in requests.append(false) },
            linearBlur: { _, _, _ in requests.append(true) }
        )
        _ = layer.evaluate(source: FilterBitmap(width: 16, height: 16), environment: environment)
        #expect(requests == [channel == "G"])
    }

    @Test
    func rotationMapsVectorsWithoutAddingTheTransformOrigin() {
        var input = FilterBitmap(width: 4, height: 4)
        input.pixels[4 * 10 + 3] = 255
        let map = FilterBitmap.flood(width: 4, height: 4, color: .init(1, 0, 0, 1))
        let result = input.displaced(
            by: map,
            scale: .init(2, 2),
            x: .red,
            y: .green,
            transform: .init(a: 0, b: 1, c: -1, d: 0, tx: 100, ty: -20),
            linear: true
        )
        #expect(result.pixel(x: 1, y: 1) == [0, 0, 0, 255])
        #expect(result.pixel(x: 2, y: 2) == [0, 0, 0, 0])
    }

    @Test(arguments: [true, false])
    func variableMapInterpolatesThePremultipliedSourceAndTransparentEdges(linear: Bool) {
        let input = FilterBitmap(
            width: 4,
            height: 1,
            pixels: [
                16, 0, 0, 255, 128, 0, 0, 128, 0, 0, 255, 255, 64, 0, 0, 255,
            ]
        )
        let map = FilterBitmap(
            width: 4,
            height: 1,
            pixels: [
                0, 0, 0, 0, 0, 0, 127, 127, 0, 0, 0, 255, 0, 0, 255, 255,
            ]
        )
        let result = input.displaced(
            by: map,
            scale: .init(1, 0),
            x: .blue,
            y: .alpha,
            transform: .identity,
            linear: linear
        )
        #expect(result.pixel(x: 0, y: 0) == [8, 0, 0, 128])
        #expect(result.pixel(x: 1, y: 0) == [64, 0, 128, 192])
        #expect(result.pixel(x: 2, y: 0) == [64, 0, 128, 192])
        #expect(result.pixel(x: 3, y: 0) == [32, 0, 0, 128])
    }

    @Test
    func fractionalMapSamplesAllFourCornersWithTransparentExtension() {
        let input = FilterBitmap(
            width: 2,
            height: 2,
            pixels: [
                255, 0, 0, 255, 0, 255, 0, 255,
                0, 0, 255, 255, 255, 255, 255, 255,
            ]
        )
        let map = FilterBitmap(
            width: 2,
            height: 2,
            pixels: [
                0, 0, 0, 255, 255, 0, 0, 255,
                0, 255, 0, 255, 255, 255, 0, 255,
            ]
        )
        func sample(_ scale: Float) -> FilterBitmap {
            input.displaced(
                by: map,
                scale: .init(scale, scale),
                x: .red,
                y: .green,
                transform: .identity,
                linear: true
            )
        }
        let outward = sample(1)
        #expect(outward.pixel(x: 0, y: 0) == [64, 0, 0, 64])
        #expect(outward.pixel(x: 1, y: 0) == [0, 64, 0, 64])
        #expect(outward.pixel(x: 0, y: 1) == [0, 0, 64, 64])
        #expect(outward.pixel(x: 1, y: 1) == [64, 64, 64, 64])
        let inward = sample(-1)
        let center: [UInt8] = [128, 128, 128, 255]
        #expect(inward.pixels == Array(repeating: center, count: 4).flatMap { $0 })
    }

    @Test
    func mapAndOutputSubregionsClipIndependently() throws {
        let layer = try filter(
            image(
                """
                <feFlood flood-color="red" x="8" width="8" result="map"/>
                <feDisplacementMap in="SourceGraphic" in2="map" x="6" width="4"
                                   scale="4" xChannelSelector="R" yChannelSelector="G"/>
                """
            )
        )
        var input = FilterBitmap(width: 16, height: 16)
        for x in 0..<16 {
            let index = 4 * (6 * 16 + x)
            input.pixels[index] = UInt8(x)
            input.pixels[index + 3] = 255
        }
        let output = layer.evaluate(source: input, environment: .init(transform: .identity, blur: { _, _, _ in }))
        #expect(output.pixel(x: 5, y: 8) == [0, 0, 0, 0])
        #expect(output.pixel(x: 6, y: 8) == [4, 0, 0, 255])
        #expect(output.pixel(x: 7, y: 8) == [5, 0, 0, 255])
        #expect(output.pixel(x: 8, y: 8) == [10, 0, 0, 255])
        #expect(output.pixel(x: 9, y: 8) == [11, 0, 0, 255])
        #expect(output.pixel(x: 10, y: 8) == [0, 0, 0, 0])
    }

    @Test
    func conversionAppliesOnlyToTheMapAndLeavesAlphaAlone() {
        var input = FilterBitmap(width: 12, height: 1)
        input.pixels[4 * 4] = 255
        input.pixels[4 * 4 + 3] = 255
        let map = FilterBitmap(
            width: 12,
            height: 1,
            pixels: Array(repeating: [64, 0, 0, 128], count: 12).flatMap { $0 }
        )
        func output(_ channel: DOM.Filter.Channel, _ linear: Bool) -> FilterBitmap {
            input.displaced(by: map, scale: .init(10, 0), x: channel, y: .alpha, transform: .identity, linear: linear)
        }
        #expect(output(.red, false) == input)
        #expect(output(.alpha, false) == output(.alpha, true))
        let linear = output(.red, true)
        #expect(linear.pixel(x: 4, y: 0) == [0, 0, 0, 0])
        #expect(linear.pixel(x: 7, y: 0)[3] > 210)
        #expect(linear.pixel(x: 7, y: 0)[3] < 220)
    }

    @Test
    func extremeDisplacementsRemainBounded() {
        let input = FilterBitmap.flood(width: 4, height: 4, color: .init(0, 1, 0, 1))
        var map = FilterBitmap(width: 4, height: 4)
        map.pixels[3] = 255
        let limit = Float.greatestFiniteMagnitude
        let matrix = LayerTree.Transform.Matrix(a: limit, b: 0, c: 0, d: limit, tx: 1, ty: -2)
        func output(_ scale: Float) -> FilterBitmap {
            input.displaced(by: map, scale: .init(scale, scale), x: .alpha, y: .alpha, transform: matrix, linear: true)
        }
        #expect(output(0) == input)
        #expect(output(limit) == FilterBitmap(width: 4, height: 4))
        #expect(output(-limit) == FilterBitmap(width: 4, height: 4))
    }

    #if canImport(CoreGraphics)
    @Test
    func visiblePixelsCanReadTheSourceOutsideTheDrawingClip() throws {
        let svg = try #require(SVG(xml: image(flood("1"))))
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        context.clip(to: CGRect(x: 0, y: 0, width: 2, height: 16))
        // Two visible pixels, two displaced pixels and one interpolation neighbour.
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 9 * 5 * 16
        limits.maxSurfacePixels = 4 * 5 * 16
        try context.draw(svg, limits: limits)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 8 * context.bytesPerRow
        // Only columns 0 and 1 are visible. The unfiltered source starts at column 2.
        #expect(row[1] == 128)
        #expect(row[3] == 255)
        #expect(row[7] == 255)
        #expect(row[11] == 0)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 719)) {
            try context.draw(svg, limits: limits)
        }
        limits.maxFilterWork += 1
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 319)) {
            try context.draw(svg, limits: limits)
        }
    }

    @Test
    func defaultScaleNeedsOnlyTheVisibleRegion() throws {
        let svg = try #require(SVG(xml: image(#"<feDisplacementMap in="SourceGraphic" in2="SourceAlpha"/>"#)))
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        context.clip(to: CGRect(x: 4, y: 0, width: 2, height: 16))
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 8 * 2 * 16
        limits.maxSurfacePixels = 4 * 2 * 16
        try context.draw(svg, limits: limits)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 8 * context.bytesPerRow
        #expect(row[3 * 4 + 3] == 0)
        #expect(row[4 * 4 + 1] == 128)
        #expect(row[5 * 4 + 3] == 255)
        #expect(row[6 * 4 + 3] == 0)
    }

    @Test
    func drawingReservesTheTwoInputsAndOneOutputForTheMap() throws {
        let svg = try #require(SVG(xml: image(flood("0.5"))))
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 9 * 16 * 16
        limits.maxSurfacePixels = 4 * 16 * 16
        try context.draw(svg, limits: limits)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 2303)) {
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
