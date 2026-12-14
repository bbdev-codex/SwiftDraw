// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import SwiftDrawDOM
import Testing

struct SVGCheckedPDFTests {
    private let xml = """
        <svg width="42.5" height="20.25">
            <rect width="42.5" height="8" fill="#ff0000"/>
            <rect y="12" width="42.5" height="8.25" fill="#0000ff"/>
        </svg>
        """

    @Test
    func fractionalMediaBoxAndPageCoordinates() throws {
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let pdf = try svg.pdfData(limits: .untrusted)
        let provider = try #require(CGDataProvider(data: pdf as CFData))
        let document = try #require(CGPDFDocument(provider))
        #expect(document.numberOfPages == 1)
        let page = try #require(document.page(at: 1))
        #expect(page.getBoxRect(.mediaBox).size == svg.size)

        let context = try #require(
            CGContext(
                data: nil,
                width: 170,
                height: 81,
                bitsPerComponent: 8,
                bytesPerRow: 680,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.scaleBy(x: 4, y: 4)
        context.drawPDFPage(page)
        let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        #expect(pixels[680 * 10] > 240)
        #expect(pixels[680 * 40 + 3] == 0)
        #expect(pixels[680 * 76 + 2] > 240)
    }

    @Test
    func outputSizeAndByteLimitsAreIndependent() throws {
        let svg = try SVG(parsing: Data(xml.utf8))
        #expect(throws: SVG.PDFError.byteLimitExceeded(192)) {
            try svg.pdfData(limits: .untrusted, maxBytes: 192)
        }
        #expect(throws: SVG.PDFError.invalidPage) {
            try svg.pdfData(size: .zero, limits: .untrusted)
        }
        var limits = SVG.Limits.untrusted
        limits.maxDimension = 128
        #expect(throws: SVG.LimitError(resource: .dimension, limit: 128)) {
            try svg.pdfData(size: CGSize(width: 256, height: 128), limits: limits)
        }

        let size = CGSize(width: 60, height: 16)
        let result = try svg.pdfData(size: size, limits: limits)
        let provider = try #require(CGDataProvider(data: result as CFData))
        let page = try #require(CGPDFDocument(provider)?.page(at: 1))
        #expect(page.getBoxRect(.mediaBox).size == size)
    }
}
#endif
