// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing

@testable import SwiftDraw

struct LinearLightBlurTests {
    private func image(_ attributes: String = "", tail: String = "") throws -> SVG {
        try #require(
            SVG(
                xml: """
                    <svg width="48" height="16">
                      <defs>
                        <filter id="f" x="0" y="0" width="48" height="16" filterUnits="userSpaceOnUse">
                          <feGaussianBlur stdDeviation="2 0" \(attributes)/>
                          \(tail)
                        </filter>
                      </defs>
                      <g filter="url(#f)">
                        <rect width="24" height="16" fill="red"/>
                        <rect x="24" width="24" height="16" fill="blue"/>
                      </g>
                    </svg>
                    """
            )
        )
    }

    @Test(arguments: ["", #"<feOffset dx="0"/>"#])
    func defaultAndExplicitColorSpace(_ tail: String) throws {
        func atBoundary(_ attributes: String) throws -> [UInt8] {
            let context = try CGContextTilingTests.makeContext(width: 48, height: 16)
            try context.draw(image(attributes, tail: tail), limits: .untrusted)
            let row = try #require(context.data) + context.bytesPerRow * 8
            let start = (row + 4 * 23).assumingMemoryBound(to: UInt8.self)
            return Array(UnsafeBufferPointer(start: start, count: 4))
        }
        let standard = try atBoundary("")
        let linear = try atBoundary(#"color-interpolation-filters="linearRGB""#)
        let encoded = try atBoundary(#"color-interpolation-filters="sRGB""#)
        #expect(standard == linear)
        #expect(linear[3] == 255)
        #expect(encoded[3] == 255)
        #expect(Int(linear[0]) + Int(linear[2]) > 330)
        #expect(abs(Int(encoded[0]) + Int(encoded[2]) - 255) < 3)
        #expect(linear[0] > linear[2])
        #expect(linear[1] == 0)
    }

    @Test
    func reservesBothFloatPlanesAndScratch() throws {
        let context = try CGContextTilingTests.makeContext(width: 48, height: 16)
        let svg = try image()
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 3 * 48 * 16 + 2 * 48
        limits.maxFilterWork = 24 * 48 * 16
        try context.draw(svg, limits: limits)
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 2399)) {
            try context.draw(svg, limits: limits)
        }
        limits.maxSurfacePixels += 1
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 18431)) {
            try context.draw(svg, limits: limits)
        }
    }

    @Test
    func darkTransparentPixelsRetainPrecisionAndRowPadding() {
        let stride = 164
        let padding: [UInt8] = [0xF0, 0xAA, 0xF0, 0xAA]
        let dark = [UInt8](repeating: 3, count: 3) + [255]
        let faded: [UInt8] = [0, 0, 128, 128]
        let row =
            Array(repeating: dark, count: 20).flatMap { $0 }
            + Array(repeating: faded, count: 20).flatMap { $0 } + padding
        var bytes = row + row
        bytes.withUnsafeMutableBytes { buffer in
            CGContext.applyGaussianBlur(
                CGSize(width: 2, height: 0),
                data: buffer.baseAddress!,
                width: 40,
                height: 2,
                bytesPerRow: stride,
                linear: true
            )
        }
        #expect(Array(bytes[40..<44]) == dark)
        #expect(Array(bytes[stride + 120..<stride + 124]) == faded)
        #expect(bytes[78] > 70)
        #expect(bytes[78] <= bytes[79])
        #expect(bytes[79] < 255)
        #expect(Array(bytes[160..<164]) == padding)
        #expect(Array(bytes.suffix(4)) == padding)
    }
}
#endif
