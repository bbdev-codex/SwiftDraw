// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDraw
@testable import SwiftDrawDOM

struct FilterConvolutionGridTests {
    private func shift(
        _ step: Float,
        edge: DOM.Filter.EdgeMode = .none,
        transform: LayerTree.Transform.Matrix = .identity
    ) -> FilterBitmap {
        var source = FilterBitmap(width: 8, height: 8)
        let index = 4 * (3 * 8 + 3)
        source.pixels.replaceSubrange(index..<index + 4, with: [255, 0, 0, 255])
        let matrix = LayerTree.FilterLayer.ConvolveMatrix(
            orderX: 2,
            orderY: 1,
            kernelMatrix: [1, 0],
            divisor: 1,
            bias: 0,
            targetX: 0,
            targetY: 0,
            edgeMode: edge,
            preserveAlpha: false,
            kernelUnitLength: SIMD2(step, 1)
        )
        let grid = matrix.grid(transform: transform, pixelScale: 1)
        return FilterBitmap.convolve(source, matrix, grid: grid, linear: false)
    }

    @Test
    func rotationAndFractionalOffsetsFollowUserAxes() {
        let rotated = shift(2, transform: .init(a: 0, b: 1, c: -1, d: 0, tx: 8, ty: 0))
        #expect(rotated.pixel(x: 3, y: 1) == [255, 0, 0, 255])
        #expect(rotated.pixel(x: 1, y: 3) == [0, 0, 0, 0])
        let half = shift(0.5)
        #expect(half.pixel(x: 2, y: 3) == [128, 0, 0, 128])
        #expect(half.pixel(x: 3, y: 3) == [128, 0, 0, 128])
        let quarter = shift(0.5, transform: .init(a: 1, b: 1, c: 0, d: 1, tx: 0, ty: 0))
        #expect(quarter.pixel(x: 2, y: 2) == [64, 0, 0, 64])
        #expect(quarter.pixel(x: 3, y: 2) == [64, 0, 0, 64])
        #expect(quarter.pixel(x: 2, y: 3) == [64, 0, 0, 64])
        #expect(quarter.pixel(x: 3, y: 3) == [64, 0, 0, 64])
    }

    @Test
    func extremeSpacingIsReducedBeforeIntegerConversion() {
        let transform = LayerTree.Transform.Matrix(a: .greatestFiniteMagnitude, b: 0, c: 0, d: 1, tx: 0, ty: 0)
        let outside = shift(.greatestFiniteMagnitude, transform: transform)
        #expect(outside.pixels.allSatisfy { $0 == 0 })
        let wrapped = shift(.greatestFiniteMagnitude, edge: .wrap, transform: transform)
        #expect(wrapped.pixel(x: 3, y: 3) == [255, 0, 0, 255])
    }

    @Test
    func singleLengthIsResolvedAgainstEachDimension() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="20" height="10">
                  <filter id="f" primitiveUnits="objectBoundingBox">
                    <feConvolveMatrix order="1" kernelMatrix="1" kernelUnitLength=".25"/>
                  </filter>
                </svg>
                """
        )
        let primitive = try #require(svg.defs.filters.first?.primitives.first)
        guard case .convolveMatrix(let matrix) = primitive.effect else {
            Issue.record("Expected a convolution matrix")
            return
        }
        let resolver = LayerTree.FilterResolver(size: .init(20, 10))
        let effect = resolver.makeConvolveMatrix(matrix, scale: .init(20, 10))
        guard case .convolveMatrix(let resolved) = effect else {
            Issue.record("Expected a resolved convolution matrix")
            return
        }
        #expect(resolved.kernelUnitLength == SIMD2(5, 2.5))
    }
}
