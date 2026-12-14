// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
@testable import SwiftDraw
import Testing

struct CGFilterBudgetTests {
    @Test
    func plainArtworkLeavesNoSharedKey() throws {
        let svg = try #require(
            SVG(xml: #"<svg width="22" height="23"><circle cx="4" cy="5" r="3"/></svg>"#)
        )
        weak var observed: CGFilterLayerCache?
        autoreleasepool {
            let cache = CGFilterLayerCache.shared(for: svg, size: svg.size)
            observed = cache
            #expect(cache.byteLimit == 0)
        }
        #expect(observed == nil)
    }

    @Test
    func sharedAllowanceIncludesCommandsBeforeFirstFill() throws {
        let svg = try #require(SVG(xml: CGFilterLayerCacheTests.filtered))
        let cache = CGFilterLayerCache.shared(for: svg, size: CGSize(width: 51, height: 42))
        #expect(cache.byteLimit == CGFilterLayerCache.sharedCostLimit - svg.retainedByteCost)
        #expect(cache.byteCount == 0)
    }

    @Test
    func replacementsAndEvictionsCountOnlyAdmittedBitmaps() throws {
        let image = try #require(try CGContextTilingTests.makeContext(width: 8, height: 8).makeImage())
        let bytes = image.bytesPerRow * image.height
        let cache = CGFilterLayerCache(byteLimit: bytes * 2)
        let original = Self.entry(image, layer: 1)
        cache.store(original)
        cache.store(original)
        #expect(cache.byteCount == bytes)
        #expect(cache.count == 1)

        let sibling = Self.entry(image, layer: 2)
        let moved = Self.entry(image, layer: 1, offset: 1)
        cache.store(sibling)
        cache.store(moved)
        #expect(cache.entry(for: original.key) == nil)
        #expect(cache.entry(for: sibling.key) != nil)
        #expect(cache.entry(for: moved.key) != nil)
        #expect(cache.byteCount == bytes * 2)

        let third = Self.entry(image, layer: 3)
        cache.store(third)
        #expect(cache.entry(for: third.key) == nil)
        #expect(cache.count == 2)
        #expect(cache.byteCount == bytes * 2)
        let svg = try #require(SVG(xml: CGFilterLayerCacheTests.filtered))
        cache.prepare(for: svg, size: svg.size)
        #expect(cache.byteCount == 0)
        cache.store(original)
        cache.removeAll()
        #expect(cache.byteCount == 0)

        let tooSmall = CGFilterLayerCache(byteLimit: bytes - 1)
        tooSmall.store(original)
        #expect(tooSmall.byteCount == 0)
        #expect(tooSmall.count == 0)
    }

    @Test
    func replayIncludesClipOffsetAndRoundsEachAxis() throws {
        let clip = CGRect(x: 2.5, y: 5.25, width: 10, height: 8)
        let size = try #require(CGFilterLayerFill.bitmapSize(for: clip))
        #expect(size.width == 13)
        #expect(size.height == 14)
    }

    @Test(arguments: [
        CGRect(x: -1, y: 0, width: 10, height: 5),
        CGRect(x: 32_768, y: 0, width: 0.1, height: 1),
        CGRect(x: 0, y: 0, width: 1e24, height: 1e-20),
        CGRect(x: 0, y: 0, width: 8191.25, height: 8192.25),
    ])
    func replayRejectsOutOfBoundsRoundedSizes(_ clip: CGRect) {
        #expect(CGFilterLayerFill.bitmapSize(for: clip) == nil)
    }

    @Test
    func cancelledCallerDoesNotStartBackgroundFill() async throws {
        let context = try CGContextTilingTests.makeContext(width: 8, height: 8)
        let counter = CGFilterLayerCacheTests.RunCounter()
        let fill = try #require(
            CGFilterLayerFill(context: context, cache: CGFilterLayerCache()) { _, _ in counter.increment() }
        )
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await fill.perform()
        }.value
        #expect(counter.value == 0)
    }

    private static func entry(_ image: CGImage, layer: Int, offset: CGFloat = 0) -> CGFilterLayerCache.Entry {
        let rect = CGRect(x: offset, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))
        let key = CGFilterLayerCache.Key(
            index: layer,
            toDevice: .identity,
            deviceRect: rect,
            maxPixels: 1024,
            isVector: false,
            colorSpace: nil
        )
        return .init(key: key, image: image, deviceRect: rect, scale: 1)
    }
}
#endif
