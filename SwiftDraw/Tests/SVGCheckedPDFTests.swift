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

    // Compare the center row of the original artwork with the same row of a 2x PDF page.
    // At odd pixel scales an edge at 11.5 units cuts a pixel exactly in half.
    private func centerRows(
        _ contents: String,
        scale: Int,
        checked: Bool = true
    ) throws -> (original: [Int], replay: [Int]) {
        let xml = #"<svg width="24" height="24">\#(contents)</svg>"#
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let data = try checked ? svg.pdfData(size: CGSize(width: 48, height: 48), limits: .untrusted) : svg.pdfData()
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let size = 24 * scale
        func alpha(replaying: Bool) throws -> [Int] {
            let context = try #require(
                CGContext(
                    data: nil,
                    width: size,
                    height: size,
                    bitsPerComponent: 8,
                    bytesPerRow: size * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            let factor = CGFloat(scale) / (replaying && checked ? 2 : 1)
            context.scaleBy(x: factor, y: factor)
            if replaying {
                context.drawPDFPage(page)
            } else {
                try context.draw(svg, limits: .untrusted)
            }
            let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
            let row = context.bytesPerRow * (size / 2)
            return (0..<size).map { Int(pixels[row + $0 * 4 + 3]) }
        }
        return try (alpha(replaying: false), alpha(replaying: true))
    }

    @Test(arguments: [1, 2, 3], [true, false])
    func opacityAppliesEdgeCoverageOnlyOnce(scale: Int, checked: Bool) throws {
        let cells = """
            <rect width="11.5" height="24" opacity=".5"/>
            <g opacity=".5"><rect x="11.5" width="12.5" height="24"/></g>
            """
        let (original, replay) = try centerRows(cells, scale: scale, checked: checked)
        let seam = 11 * scale + scale / 2
        for i in original.indices {
            // Two paints with 50% opacity and half coverage give 1 - (1 - .25)^2.
            let expected = i == seam && !scale.isMultiple(of: 2) ? 112 : 128
            #expect(abs(original[i] - expected) <= 1)
            #expect(abs(replay[i] - expected) <= 1)
        }
    }

    @Test
    func opacityMultipliesFillAlphaAndIsolatesMultiplePaints() throws {
        let marks = """
            <rect width="4" height="24" fill-opacity=".5" opacity=".5"/>
            <rect x="4" width="4" height="24"/>
            <g opacity=".5">
              <rect x="8" width="4" height="24" opacity=".5"/>
              <rect x="12" width="6" height="24"/>
              <rect x="14" width="4" height="24"/>
            </g>
            <rect x="20" y="4" width="3" height="16" fill="red" stroke="blue" stroke-width="2" opacity=".5"/>
            """
        let (original, replay) = try centerRows(marks, scale: 1)
        for row in [original, replay] {
            #expect(abs(row[2] - 64) <= 1)
            #expect(row[6] == 255)
            #expect(abs(row[10] - 64) <= 1)
            #expect(abs(row[15] - 128) <= 1)
            #expect(abs(row[20] - 128) <= 1)
        }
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
