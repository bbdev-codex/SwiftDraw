// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
@testable import SwiftDraw
import Testing

struct CGOffscreenSizeTests {
    @Test(arguments: [
        CGSize(width: 23, height: 11),
        CGSize(width: 101, height: 23),
        CGSize(width: 11, height: 23),
        CGSize(width: 37, height: 37),
        CGSize(width: 1, height: 2_000_000),
        CGSize(width: 2_000_000, height: 1),
    ])
    func maskAndFilterAgreeOnTheRoundedAllocation(_ size: CGSize) throws {
        let limit = 37
        let rect = CGRect(origin: .zero, size: size)
        var charged = 0
        let mask = try #require(
            CGContext.makeLuminanceMask(deviceRect: rect, oversample: 2, maxPixels: limit) { pixels in
                charged = pixels
                return pixels <= limit
            }
        )
        let bitmap = try #require(
            CGFilterLayer.make(
                deviceRect: rect,
                blurs: [],
                maxPixels: limit,
                oversample: 2,
                colorSpace: nil
            )?.offscreen
        )
        #expect(bitmap.width == mask.width)
        #expect(bitmap.height == mask.height)
        #expect(charged == bitmap.width * bitmap.height)
        #expect((1...limit).contains(charged))
        #expect(max(bitmap.width, bitmap.height) <= 24)
    }

    @Test
    func nonSquareMaskFitsTheRealDefaultCap() {
        let size = CGSize(width: 8192, height: 4096)
        let limit = CGRenderer.maxMaskPixels
        let scale = CGFilterLayer.makeScale(size: size, maxPixels: limit, oversample: 1)
        let width = (size.width * scale).rounded(.up)
        let height = (size.height * scale).rounded(.up)
        #expect(width * height <= CGFloat(limit))
        #expect(scale.isApproximately(1 / CGFloat(2).squareRoot(), tolerance: 0.001))
    }

    @Test
    func oneRowStillHonoursThePixelAllowance() throws {
        let mask = try #require(
            CGContext.makeLuminanceMask(
                deviceRect: CGRect(x: 0, y: 0, width: 10_000, height: 1),
                oversample: 1,
                maxPixels: 5
            )
        )
        #expect(mask.width == 5)
        #expect(mask.height == 1)
    }
}
#endif
