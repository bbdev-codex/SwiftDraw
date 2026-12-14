// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct CGPatternTransformTests {
    enum Output: Equatable, Sendable {
        case bitmap, pdf, checkedPDF
    }

    private func panel() throws -> SVG {
        let xml = """
            <svg width="80" height="56">
              <defs>
                <pattern id="tile" patternUnits="userSpaceOnUse" width="32" height="24">
                  <rect width="32" height="24" fill="#18365b"/>
                  <rect width="32" height="6" fill="#f8bc45"/>
                  <rect x="4" y="12" width="8" height="8" fill="#14756b"/>
                </pattern>
              </defs>
              <g transform="translate(8 4)">
                <rect width="64" height="48" fill="url(#tile)"/>
              </g>
            </svg>
            """
        return try SVG(parsing: Data(xml.utf8), limits: .untrusted)
    }

    private func canvas(scale: Int) throws -> CGContext {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(
            CGContext(
                data: nil,
                width: 80 * scale,
                height: 56 * scale,
                bitsPerComponent: 8,
                bytesPerRow: 80 * scale * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
    }

    @Test(arguments: [Output.bitmap, .pdf, .checkedPDF], [1, 2, 3])
    func translatedTileFollowsTheFlipAndScale(output: Output, scale: Int) throws {
        let svg = try panel()
        let context = try canvas(scale: scale)
        switch output {
        case .bitmap:
            let baseCTM = context.ctm
            context.translateBy(x: 0, y: CGFloat(context.height))
            context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            let before = context.ctm
            try context.draw(svg, baseCTM: baseCTM, limits: .untrusted)
            #expect(context.ctm == before)
        case .pdf, .checkedPDF:
            let data: Data
            if output == .checkedPDF {
                data = try svg.pdfData(size: CGSize(width: 160, height: 112), limits: .untrusted)
            } else {
                data = try svg.pdfData()
            }
            let provider = try #require(CGDataProvider(data: data as CFData))
            let document = try #require(CGPDFDocument(provider))
            let page = try #require(document.page(at: 1))
            let box = page.getBoxRect(.mediaBox)
            context.scaleBy(x: CGFloat(context.width) / box.width, y: CGFloat(context.height) / box.height)
            context.drawPDFPage(page)
        }
        context.flush()
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        func pixel(_ x: Int, _ y: Int) -> [Int] {
            let offset = (y * context.width + x) * scale * 4
            return (0..<4).map { Int(bytes[offset + $0]) }
        }
        for x in [8, 40] {
            for y in [4, 28] {
                #expect(pixel(x + 15, y + 3) == [248, 188, 69, 255])
                #expect(pixel(x + 8, y + 16) == [20, 117, 107, 255])
                #expect(pixel(x + 8, y + 9) == [24, 54, 91, 255])
            }
        }
        #expect(pixel(4, 10)[3] == 0)
    }

    @Test
    func explicitBaseStillChargesTransformedDevicePixels() throws {
        let svg = try panel()
        let context = try canvas(scale: 2)
        let baseCTM = context.ctm
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: 2, y: -2)
        var limits = SVG.Limits.untrusted
        limits.maxOutputPixels = context.width * context.height - 1
        #expect(throws: SVG.LimitError(resource: .outputPixels, limit: limits.maxOutputPixels)) {
            try context.draw(svg, baseCTM: baseCTM, limits: limits)
        }
        limits.maxOutputPixels += 1
        try context.draw(svg, baseCTM: baseCTM, limits: limits)
    }

    @Test
    func invalidBaseTransformCannotDefinePatternSpace() throws {
        let svg = try panel()
        let context = try canvas(scale: 1)
        let singular = CGAffineTransform(scaleX: 1, y: 0)
        let invalid = CGAffineTransform(translationX: 0, y: .infinity)
        for transform in [singular, invalid] {
            #expect(throws: SVG.DrawingError.invalidViewport) {
                try context.draw(svg, baseCTM: transform, limits: .untrusted)
            }
        }
    }
}
#endif
