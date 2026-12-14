// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

struct CGGradientPDFTests {
    private let shine = """
        <linearGradient id="paint" x2="0" y2="1">
            <stop stop-color="#bbb" stop-opacity=".1"/>
            <stop offset="1" stop-color="black" stop-opacity=".1"/>
        </linearGradient>
        """

    private let fade = """
        <linearGradient id="paint">
            <stop stop-color="#ff0000" stop-opacity="0"/>
            <stop offset="1" stop-color="#00ff00"/>
        </linearGradient>
        """

    private func drawing(_ body: String) throws -> SVG {
        try SVG(parsing: Data("<svg width='100' height='40'>\(body)</svg>".utf8), limits: .untrusted)
    }

    private func raster(_ svg: SVG, scale: Int, pdf: Bool) throws -> [UInt8] {
        let width = 100 * scale, height = 40 * scale
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        if pdf {
            let data = try svg.pdfData(size: CGSize(width: 200, height: 80), limits: .untrusted)
            let provider = try #require(CGDataProvider(data: data as CFData))
            let document = try #require(CGPDFDocument(provider))
            let page = try #require(document.page(at: 1))
            context.scaleBy(x: CGFloat(scale) / 2, y: CGFloat(scale) / 2)
            context.drawPDFPage(page)
        } else {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            try context.draw(svg, limits: .untrusted)
        }
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Array(UnsafeBufferPointer(start: bytes, count: width * height * 4))
    }

    private func expectPixel(
        _ rgba: [UInt8],
        _ x: Int,
        _ y: Int,
        _ target: [Int],
        scale: Int = 1,
        tolerance: Int = 3,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let index = (y * 100 * scale + x) * scale * 4
        let pixel = rgba[index..<(index + 4)].map(Int.init)
        #expect(
            zip(pixel, target).allSatisfy { abs($0 - $1) <= tolerance },
            "At \(x), \(y) expected \(target), got \(pixel)",
            sourceLocation: sourceLocation
        )
    }

    @Test(arguments: [false, true])
    func constantBadgeShineKeepsTheColorUnderneath(pdf: Bool) throws {
        let svg = try drawing(
            """
            \(shine)
            <rect width="100" height="40" fill="#1769aa"/>
            <rect width="100" height="40" fill="url(#paint)"/>
            """
        )
        let bitmap = try raster(svg, scale: 1, pdf: pdf)
        expectPixel(bitmap, 50, 2, [38, 112, 171, 255])
        expectPixel(bitmap, 50, 37, [22, 96, 154, 255])
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 0
        #expect(try !svg.pdfData(limits: limits).isEmpty)
    }

    @Test(arguments: [1, 2, 3])
    func varyingAlphaCombinesWithFillOpacity(scale: Int) throws {
        let svg = try drawing(
            """
            \(fade)
            <rect width="100" height="40" fill="url(#paint)" fill-opacity=".75"/>
            """
        )
        let direct = try raster(svg, scale: scale, pdf: false)
        let page = try raster(svg, scale: scale, pdf: true)
        for x in [5, 25, 50, 75, 95] {
            let t = (Double(x) + 0.5 / Double(scale)) / 100
            let a = t * 0.75 * 255
            let expected = [Int(((1 - t) * a).rounded()), Int((t * a).rounded()), 0, Int(a.rounded())]
            expectPixel(direct, x, 20, expected, scale: scale)
            expectPixel(page, x, 20, expected, scale: scale)
        }
    }

    @Test
    func radialOverlayOnTranslucentArtworkHonorsClipAndTransform() throws {
        let svg = try drawing(
            """
            <radialGradient id="paint">
                <stop stop-color="#fcf6ef"/>
                <stop offset=".5" stop-color="#f3c478" stop-opacity=".65"/>
                <stop offset="1" stop-color="#c14362" stop-opacity="0"/>
            </radialGradient>
            <clipPath id="c"><circle cx="50" cy="20" r="18"/></clipPath>
            <rect width="100" height="40" fill="#1b527c" opacity=".55"/>
            <g clip-path="url(#c)">
                <rect transform="translate(20 0)" width="60" height="40" fill="url(#paint)" fill-opacity=".7"/>
            </g>
            <rect x="85" y="5" width="10" height="30" fill="#1769aa"/>
            """
        )
        let direct = try raster(svg, scale: 1, pdf: false)
        let page = try raster(svg, scale: 1, pdf: true)
        for (x, y) in [(50, 20), (35, 20), (50, 8), (55, 36), (29, 20), (90, 20)] {
            let offset = (y * 100 + x) * 4
            expectPixel(page, x, y, direct[offset..<(offset + 4)].map(Int.init), tolerance: 4)
        }
    }

    @Test
    func translucentStrokeRetainsItsOutlineAndOuterMask() throws {
        let svg = try drawing(
            """
            \(fade)
            <mask id="m"><rect x="25" width="50" height="40" fill="white"/></mask>
            <g mask="url(#m)">
                <rect x="5" y="5" width="90" height="30" stroke-width="6"
                      stroke-opacity=".6" stroke="url(#paint)" fill="none"/>
            </g>
            """
        )
        let direct = try raster(svg, scale: 1, pdf: false)
        let page = try raster(svg, scale: 1, pdf: true)
        expectPixel(direct, 50, 5, [38, 39, 0, 77])
        expectPixel(page, 50, 5, [38, 39, 0, 77])
        expectPixel(page, 50, 20, [0, 0, 0, 0])
        expectPixel(page, 80, 5, [0, 0, 0, 0])
    }

    @Test
    func transformedGradientUsesOnlyTheVisibleDeviceClip() throws {
        let svg = try drawing(
            """
            <linearGradient id="paint" gradientTransform="rotate(45 .5 .5)">
                <stop stop-color="#1769aa" stop-opacity=".25"/>
                <stop offset="1" stop-color="#dd9944" stop-opacity=".8"/>
            </linearGradient>
            <rect width="100" height="40" fill="url(#paint)"/>
            """
        )
        // Allow up to one extra device pixel on either edge for outward rounding.
        // At 2× a 100 × 40 point page should never need a larger opacity ramp.
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 102 * 42 * 4
        #expect(try !svg.pdfData(limits: limits).isEmpty)
        let direct = try raster(svg, scale: 1, pdf: false)
        let page = try raster(svg, scale: 1, pdf: true)
        for (x, y) in [(1, 1), (50, 20), (98, 38)] {
            let offset = (y * 100 + x) * 4
            expectPixel(page, x, y, direct[offset..<(offset + 4)].map(Int.init), tolerance: 4)
        }
    }

    @Test
    func checkedPDFBudgetsGradientMask() throws {
        let svg = try drawing(
            """
            \(fade)
            <rect width="100" height="40" fill="url(#paint)"/>
            """
        )
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 8
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 8)) {
            try svg.pdfData(limits: limits)
        }
        limits = .untrusted
        limits.maxWork = 500
        #expect(throws: SVG.LimitError(resource: .work, limit: 500)) {
            try svg.pdfData(limits: limits)
        }
        #expect(try !svg.pdfData(limits: .untrusted).isEmpty)
    }
}
#endif
