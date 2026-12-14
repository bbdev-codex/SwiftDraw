// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDraw
@testable import SwiftDrawDOM

struct FilterLightingTests {
    private let white = SIMD4<Float>(repeating: 1)

    private func model(
        _ source: DOM.Filter.Light,
        surfaceScale: Float = 1,
        exponent: Float? = nil,
        spacing: SIMD2<Float>? = nil,
        origin: LayerTree.Point = .zero,
        scale: LayerTree.Size = .init(1, 1)
    ) throws -> LayerTree.FilterLayer.Lighting {
        let model = DOM.Filter.Lighting(
            source: source,
            color: .keyword(.white),
            surfaceScale: surfaceScale,
            constant: 1,
            specularExponent: exponent,
            kernelUnitLength: spacing
        )
        return try #require(LayerTree.FilterLayer.Lighting(model, color: .none, origin: origin, scale: scale))
    }

    @Test
    func boundingBoxTransformsLightAndKernelCoordinates() throws {
        let light = try model(
            .spot(origin: SIMD3(0.5, 0.25, 1), target: SIMD3(0.75, 0.5, 0), exponent: 5, coneAngle: 25),
            surfaceScale: 0.5,
            spacing: SIMD2(0.25, 0.125),
            origin: .init(10, 20),
            scale: .init(20, 20)
        )
        let expected = DOM.Filter.Light.spot(
            origin: SIMD3(20, 25, 20),
            target: SIMD3(25, 30, 0),
            exponent: 5,
            coneAngle: 25
        )
        #expect(light.source == expected)
        #expect(light.surfaceScale.isApproximately(0.5, tolerance: 0.001))
        #expect(light.kernelUnitLength == SIMD2(5, 2.5))
    }

    @Test
    func diffuseUsesOpaqueCoverageAndSelectedColorSpace() throws {
        let input = FilterBitmap(width: 3, height: 1)
        let light = try model(.distant(azimuth: 0, elevation: 30))
        let encoded = input.lit(by: light, color: white, transform: .identity, linear: false)
        let linear = input.lit(by: light, color: white, transform: .identity, linear: true)
        #expect(encoded.pixel(x: 0, y: 0) == [128, 128, 128, 255])
        #expect(linear.pixel(x: 1, y: 0) == [188, 188, 188, 255])
    }

    @Test
    func halfwayVectorAndSpecularAlpha() throws {
        let input = FilterBitmap(width: 1, height: 1)
        let light = try model(.distant(azimuth: 0, elevation: 0), exponent: 2)
        let tint = SIMD4<Float>(0.25, 1, 0.5, 1)
        let result = input.lit(by: light, color: tint, transform: .identity, linear: false)
        #expect(result.pixel(x: 0, y: 0) == [32, 128, 64, 128])
    }

    @Test
    func pointAndSpotDirectionsUsePixelCenters() throws {
        let input = FilterBitmap(width: 3, height: 3)
        let point = SIMD3<Float>(1.5, 1.5, 1)
        let omni = try model(.point(point))
        let spot = try model(.spot(origin: point, target: SIMD3(1.5, 1.5, 0), exponent: 1, coneAngle: 30))
        let a = input.lit(by: omni, color: white, transform: .identity, linear: false)
        let b = input.lit(by: spot, color: white, transform: .identity, linear: false)
        #expect(a.pixel(x: 1, y: 1) == [255, 255, 255, 255])
        #expect(a.pixel(x: 1, y: 2) == [180, 180, 180, 255])
        #expect(b.pixel(x: 1, y: 1) == [255, 255, 255, 255])
        #expect(b.pixel(x: 1, y: 2) == [0, 0, 0, 255])
    }

    @Test
    func inverseSpotFocusCancelsDiffuseFalloffInsideTheCone() throws {
        let input = FilterBitmap(width: 3, height: 3)
        let spot = try model(
            .spot(origin: SIMD3(1.5, 1.5, 1), target: SIMD3(1.5, 1.5, 0), exponent: -1, coneAngle: 50)
        )
        let tint = SIMD4<Float>(0.25, 0.5, 0.75, 1)
        let pixels = input.lit(by: spot, color: tint, transform: .identity, linear: false)
        // On this flat plane N·L is exactly the cosine of the angle to the beam axis.
        // Their product with exponent -1 equals 1 at the centre and at 45 degrees.
        #expect(pixels.pixel(x: 1, y: 1) == [64, 128, 191, 255])
        #expect(pixels.pixel(x: 1, y: 2) == [64, 128, 191, 255])
        #expect(pixels.pixel(x: 2, y: 2) == [0, 0, 0, 255])
    }

    @Test(arguments: [false, true])
    func extremeFocusSaturatesOnlyIlluminatedChannels(linear: Bool) throws {
        let input = FilterBitmap(width: 3, height: 3)
        let spot = try model(
            .spot(
                origin: SIMD3(1.5, 1.5, 1),
                target: SIMD3(1.5, 1.5, 0),
                exponent: -Float.greatestFiniteMagnitude,
                coneAngle: 50
            ),
            exponent: 4
        )
        let tint = SIMD4<Float>(0, 0, 0.25, 1)
        let pixels = input.lit(by: spot, color: tint, transform: .identity, linear: linear)
        #expect(pixels.pixel(x: 1, y: 1) == [0, 0, linear ? 13 : 64, linear ? 13 : 64])
        #expect(pixels.pixel(x: 1, y: 2) == [0, 0, 255, 255])
        #expect(pixels.pixel(x: 2, y: 2) == [0, 0, 0, 0])
    }

    @Test
    func opposingExtremeExponentsPreserveTheHighlight() throws {
        let input = FilterBitmap(width: 2, height: 1)
        let source = DOM.Filter.Light.spot(
            origin: SIMD3(0.5, 0.5, 0),
            target: SIMD3(1.5, 0.5, -1),
            exponent: -4096,
            coneAngle: nil
        )
        let surface = try model(source, exponent: 4096)
        let tint = SIMD4<Float>(0, 0.25, 0.5, 1)
        let pixels = input.lit(by: surface, color: tint, transform: .identity, linear: false)
        // The light grazes the surface at pixel 1. The halfway vector and the beam
        // each make a 45 degree angle, giving (1/√2)^4096 × (1/√2)^-4096 = 1.
        #expect(pixels.pixel(x: 1, y: 0) == [0, 64, 128, 128])
        // Pure diffuse light has zero contribution at grazing incidence.
        let diffuse = try model(source)
        let dark = input.lit(by: diffuse, color: tint, transform: .identity, linear: false)
        #expect(dark.pixel(x: 1, y: 0) == [0, 0, 0, 255])
    }

    @Test
    func mirroredDeviceCoordinatesPreserveUserLightDirection() throws {
        let input = FilterBitmap(width: 3, height: 1)
        let light = try model(.point(SIMD3(0.5, 0.5, 1)))
        let mirror = LayerTree.Transform.Matrix(a: -1, b: 0, c: 0, d: 1, tx: 3, ty: 0)
        let result = input.lit(by: light, color: white, transform: mirror, linear: false)
        #expect(result.pixel(x: 2, y: 0) == [255, 255, 255, 255])
        #expect(result.pixel(x: 0, y: 0) == [114, 114, 114, 255])
    }

    @Test
    func normalGradientRespectsScaleAndKernelSpacing() throws {
        var input = FilterBitmap(width: 5, height: 1)
        for x in 0..<5 { input.pixels[x * 4 + 3] = UInt8(x * 32) }
        let source = DOM.Filter.Light.distant(azimuth: 180, elevation: 0)
        let native = try model(source)
        let explicit = try model(source, spacing: SIMD2(0.75, 1))
        let transform = LayerTree.Transform.Matrix(a: 2, b: 0, c: 0, d: 1, tx: 0, ty: 0)
        let a = input.lit(by: native, color: white, transform: transform, linear: false)
        let b = input.lit(by: explicit, color: white, transform: transform, linear: false)
        #expect(a.pixel(x: 2, y: 0) == [114, 114, 114, 255])
        #expect(b.pixel(x: 2, y: 0) == a.pixel(x: 2, y: 0))
    }
}

struct FilterHeightMapTests {
    @Test(arguments: Array(0..<9))
    func slopeAcrossCornersEdgesAndInterior(_ index: Int) {
        var input = FilterBitmap(width: 3, height: 3)
        for i in 0..<9 {
            input.pixels[4 * i + 3] = UInt8((i % 3) * 16 + (i / 3) * 32)
        }
        input.pixels.withUnsafeBufferPointer { bytes in
            let map = FilterHeightMap(alpha: bytes.baseAddress! + 3, width: 3, height: 3)
            let x = index % 3
            let y = index / 3
            let native = map.gradient(x: x, y: y)
            let kernel = FilterKernelGrid(units: SIMD2(0.5, 0.25), transform: .identity)
            let fractional = map.gradient(x: x, y: y, kernel: kernel)
            #expect(native.x.isApproximately(32.0 / 255, tolerance: 0.00001))
            #expect(native.y.isApproximately(64.0 / 255, tolerance: 0.00001))
            #expect(fractional.x.isApproximately(16.0 / 255, tolerance: 0.00001))
            #expect(fractional.y.isApproximately(16.0 / 255, tolerance: 0.00001))
        }
    }
}
