// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing
@testable import SwiftDraw

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct SVGExportLimitsTests {
    private let xml = #"<svg width="16" height="16"><rect width="16" height="16" fill="blue"/></svg>"#

    @Test(arguments: [CGFloat.nan, .infinity, -.infinity, .greatestFiniteMagnitude, 1e12])
    func invalidScalesAreRejectedBeforeAllocation(_ scale: CGFloat) throws {
        let svg = try #require(SVG(xml: xml))
        let context = try CGContextTilingTests.makeContext(width: 1, height: 1)
        let bounds = CGRect(origin: .zero, size: svg.size)
        #expect(context.makeTileImage(svg, from: bounds, scale: scale) == nil)
        #expect(!SVG.canRasterize(size: svg.size, scale: scale))
        #if canImport(AppKit) || canImport(UIKit)
        #expect(throws: (any Error).self) { _ = try svg.pngData(scale: scale) }
        #expect(throws: (any Error).self) { _ = try svg.jpegData(scale: scale) }
        #endif
    }

    @Test
    func rasterChecksApplyAtTheFinalScale() throws {
        #expect(SVG.canRasterize(size: CGSize(width: 32768, height: 1), scale: 1))
        #expect(!SVG.canRasterize(size: CGSize(width: 32768.01, height: 1), scale: 1))
        #expect(!SVG.canRasterize(size: CGSize(width: 4097, height: 4097), scale: 2))
        #expect(!SVG.canRasterize(size: CGSize(width: -10, height: 4), scale: 1))
        #expect(!SVG.canRasterize(size: .zero, scale: 1))
        let source = try #require(SVG(xml: xml))
        let oversize = source.sized(CGSize(width: 1_000_000, height: 1))
        #if canImport(AppKit) || canImport(UIKit)
        #expect(throws: (any Error).self) { _ = try oversize.pngData(scale: 1) }
        #expect(throws: (any Error).self) { _ = try oversize.jpegData(scale: 1) }
        #expect(try !source.pngData(scale: 1).isEmpty)
        #expect(try !source.jpegData(scale: 1).isEmpty)
        #endif
        #if canImport(UIKit)
        #expect(oversize.rasterize(scale: 1).cgImage == nil)
        #expect(UIImage(oversize).cgImage == nil)
        let huge = #"<svg width="1000000" height="1"><rect width="1" height="1"/></svg>"#
        #expect(UIImage(svgData: Data(huge.utf8)) == nil)
        #elseif canImport(AppKit)
        #expect(oversize.rasterize(with: oversize.size, scale: 1).size == .zero)
        #expect(source.makeBitmap(width: Int.max, height: 1, isOpaque: false) == nil)
        #endif
    }

    @Test
    func degenerateTileGridsDoNotAllocate() {
        let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        for side in [CGFloat.zero, -1, .nan, .infinity, .leastNonzeroMagnitude, 0.00001] {
            let size = CGSize(width: side, height: side)
            #expect(CGContext.tiles(of: size, in: bounds, visible: bounds).isEmpty)
        }
        let clipped = CGRect(x: 8, y: 8, width: 1, height: 1)
        #expect(CGContext.tiles(of: CGSize(width: 1, height: 1), in: bounds, visible: clipped) == [clipped])
    }
}
#endif
