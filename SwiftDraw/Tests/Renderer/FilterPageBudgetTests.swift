// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct FilterPageBudgetTests {
    @Test
    func skewedColorFiltersFitThePageAtItsAuthoredResolution() throws {
        let xml = #"""
            <svg viewBox="0 0 200 200" xmlns="http://www.w3.org/2000/svg">
              <title>Blurred harbor lights</title>
              <defs>
                <filter id="lights" filterUnits="userSpaceOnUse" x="-20" y="-20" width="200" height="200">
                  <feGaussianBlur in="SourceGraphic" stdDeviation="2" color-interpolation-filters="sRGB" result="near"/>
                  <feGaussianBlur in="SourceGraphic" stdDeviation="2" color-interpolation-filters="linearRGB"/>
                  <feOffset dx="8" dy="72" result="far"/>
                  <feMerge>
                    <feMergeNode in="near"/>
                    <feMergeNode in="far"/>
                  </feMerge>
                </filter>
              </defs>
              <g transform="skewX(30) translate(-18 0)" filter="url(#lights)">
                <rect x="26" y="28" width="36" height="44" rx="6" fill="#ee331e"/>
                <rect x="62" y="28" width="36" height="44" rx="6" fill="#1537ec"/>
              </g>
            </svg>
            """#
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        let context = try CGContextTilingTests.makeContext(width: 400, height: 400)
        let pdf = try svg.pdfData(size: CGSize(width: 400, height: 400), limits: .untrusted)
        let provider = try #require(CGDataProvider(data: pdf as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        #expect(page.getBoxRect(.mediaBox) == CGRect(x: 0, y: 0, width: 400, height: 400))
        context.drawPDFPage(page)
        let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        // Check the centers of both pairs of lights and the clear channel separating them.
        for (x, y) in [(55, 50), (105, 122)] {
            let row = data + (y * 2) * context.bytesPerRow
            #expect(row[x * 8] > 210)
            #expect(row[x * 8 + 2] < 60)
            #expect(row[(x + 36) * 8 + 2] > 210)
            #expect(row[(x + 36) * 8] < 60)
        }
        #expect(data[172 * context.bytesPerRow + 98 * 8 + 3] == 0)
    }

    @Test
    func nativePageSamplingIsTheDefaultFloorAndAClientCanRequestLess() throws {
        let xml = """
            <svg width="48" height="16">
              <filter id="mix" x="0" y="0" width="48" height="16" filterUnits="userSpaceOnUse">
                <feGaussianBlur stdDeviation="2" color-interpolation-filters="linearRGB"/>
              </filter>
              <g filter="url(#mix)">
                <rect width="24" height="16" fill="red"/>
                <rect x="24" width="24" height="16" fill="blue"/>
              </g>
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 24 * 48 * 16
        let data = try svg.pdfData(limits: limits)
        #expect(!data.isEmpty)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: limits.maxFilterWork)) {
            _ = try svg.pdfData(limits: limits)
        }
        limits.maxFilterDownsamplingFactor = 2
        limits.maxFilterWork = 24 * 24 * 8
        let reduced = try svg.pdfData(limits: limits)
        let provider = try #require(CGDataProvider(data: reduced as CFData))
        let page = try #require(CGPDFDocument(provider)?.page(at: 1))
        #expect(page.getBoxRect(.mediaBox) == CGRect(x: 0, y: 0, width: 48, height: 16))
        let context = try CGContextTilingTests.makeContext(width: 48, height: 16)
        context.drawPDFPage(page)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 8 * context.bytesPerRow
        #expect(pixels[4 * 9] > 230)
        #expect(pixels[4 * 38 + 2] > 230)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: limits.maxFilterWork)) {
            _ = try svg.pdfData(limits: limits)
        }
    }

    @Test
    func anAlphaOnlyConsumerKeepsItsFullBlurResolution() throws {
        let region = LayerTree.Rect(x: 0, y: 0, width: 16, height: 16)
        let filter = LayerTree.FilterLayer(
            region: region,
            primitives: [
                .init(
                    effect: .gaussianBlur(stdDeviation: 2, stdDeviationY: 2),
                    inputs: [.sourceGraphic],
                    subregion: region,
                    colorInterpolation: .linearRGB
                ),
                .init(
                    effect: .composite(.in),
                    inputs: [.sourceGraphic, .primitive(0)],
                    subregion: region,
                    colorInterpolation: .sRGB
                ),
            ]
        )
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 8 * 32 * 32
        limits.maxFilterDownsamplingFactor = 4
        try SVGExecution.run(limits: limits) {
            let mask = try #require(
                filter.storage(
                    size: CGSize(width: 16, height: 16),
                    scale: 2,
                    toDevice: .identity,
                    isBlurChain: false
                )
            )
            #expect(mask.scale == 2)
            #expect(mask.resources.work == limits.maxFilterWork)
            #expect(mask.resources.colorWork == 0)
        }
    }

    @Test
    func samplingUsesTheUnspentWorkAndTheRoundedSurfaceSizes() throws {
        let region = LayerTree.Rect(x: 0, y: 0, width: 31, height: 17)
        let filter = LayerTree.FilterLayer(region: region, effects: [.gaussianBlur(stdDeviation: 1, stdDeviationY: 1)])
        var limits = SVG.Limits.untrusted
        limits.maxFilterDownsamplingFactor = 4
        limits.maxFilterWork = 10000
        limits.maxSurfacePixels = 300
        try SVGExecution.run(limits: limits) {
            try SVGExecution.charge(.filterWork, 10000 - 6 * 16 * 9)
            let held = try #require(SVGExecution.SurfaceReservation(pixels: 12))
            defer { withExtendedLifetime(held) {} }
            let value = try #require(
                filter.storage(
                    size: CGSize(width: 31, height: 17),
                    scale: 2,
                    toDevice: .identity,
                    isBlurChain: true
                )
            )
            #expect(value.width == 16)
            #expect(value.height == 9)
            #expect(value.scale >= 0.5)
            #expect(SVGExecution.remaining(.filterWork) == 864)
            #expect(SVGExecution.remaining(.surfacePixels) == 288)
            let allocated = try #require(value.resources.reserve())
            withExtendedLifetime(allocated) {
                #expect(SVGExecution.remaining(.filterWork) == 0)
                #expect(SVGExecution.remaining(.surfacePixels) == 0)
            }
        }
        try SVGExecution.run(limits: .untrusted) {
            let normal = try #require(
                filter.storage(
                    size: CGSize(width: 31, height: 17),
                    scale: 2,
                    toDevice: .identity,
                    isBlurChain: true
                )
            )
            #expect(normal.width == 62)
            #expect(normal.height == 34)
            #expect(normal.scale == 2)
        }
    }
}
#endif
