// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

struct FilterConvolutionDrawingTests {
    private func image(_ attributes: String, x: Int = 8) throws -> SVG {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="16" height="8">
              <filter id="f" x="0" y="0" width="16" height="8" filterUnits="userSpaceOnUse">
                <feConvolveMatrix \(attributes)/>
              </filter>
              <rect x="\(x)" width="2" height="8" fill="red" filter="url(#f)"/>
            </svg>
            """
        return try SVG(parsing: Data(xml.utf8), limits: .untrusted)
    }

    @Test(arguments: [false, true])
    func pdfOversamplingPreservesShiftAtPageResolution(explicit: Bool) throws {
        let unit = explicit ? #"kernelUnitLength="2""# : ""
        let svg = try image(#"order="2 1" kernelMatrix="1 0" targetX="0" edgeMode="none" \#(unit)"#)
        let size = CGSize(width: 32, height: 16)
        let direct = try CGContextTilingTests.makeContext(width: 32, height: 16)
        try direct.draw(svg, in: CGRect(origin: .zero, size: size), limits: .untrusted)
        let data = try svg.pdfData(size: size, limits: .untrusted)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let replay = try CGContextTilingTests.makeContext(width: 32, height: 16)
        replay.drawPDFPage(page)
        // The image starts at x=16. One device pixel or two user units (four
        // device pixels) move it left in direct drawing and in the PDF.
        let start = explicit ? 12 : 15
        func check(_ context: CGContext) throws {
            let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + context.bytesPerRow * 8
            #expect(row[(start - 1) * 4 + 3] < 40)
            #expect(row[start * 4 + 3] > 210)
            #expect(row[(start + 3) * 4 + 3] > 210)
            #expect(row[(start + 4) * 4 + 3] < 40)
        }
        try check(direct)
        try check(replay)
    }

    @Test(
        arguments: [
            (#"in="SourceAlpha" order="3" kernelMatrix="1 2 3 4""#, [0, 0, 0, 255]),
            (#"order="1" kernelMatrix="2" divisor="0""#, [255, 0, 0, 255]),
        ] as [(String, [UInt8])]
    )
    func malformedCountAndZeroDivisorKeepTheSelectedPixels(attributes: String, expected: [UInt8]) throws {
        let svg = try image(attributes)
        let context = try CGContextTilingTests.makeContext(width: 16, height: 8)
        try context.draw(svg, limits: .untrusted)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + context.bytesPerRow * 4
        let bytes = UnsafeBufferPointer(start: row, count: 16 * 4)
        #expect(Array(bytes[28..<32]) == [0, 0, 0, 0])
        #expect(Array(bytes[32..<36]) == expected)
        #expect(Array(bytes[36..<40]) == expected)
        #expect(Array(bytes[40..<44]) == [0, 0, 0, 0])
    }

    @Test
    func wrapReadsTheOppositeEdgeWhenClipped() throws {
        let svg = try image(#"order="2 1" kernelMatrix="1 0" targetX="0" edgeMode="wrap""#, x: 0)
        let context = try CGContextTilingTests.makeContext(width: 16, height: 8)
        context.clip(to: CGRect(x: 15, y: 0, width: 1, height: 8))
        try context.draw(svg, limits: .untrusted)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + context.bytesPerRow * 4
        #expect(row[15 * 4] == 255)
        #expect(row[15 * 4 + 3] == 255)
        #expect(row[3] == 0)
    }

    @Test
    func fractionalGridChargesMaximumTapsBeforeAllocation() throws {
        let svg = try image(#"order="2" kernelMatrix="1 1 1 1" kernelUnitLength=".5 .75""#)
        let context = try CGContextTilingTests.makeContext(width: 16, height: 8)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 4 * 4 * 16 * 8
        limits.maxSurfacePixels = 7 * 16 * 8 + 12 * 16
        try context.draw(svg, limits: limits)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 2047)) {
            try context.draw(svg, limits: limits)
        }
        limits.maxFilterWork += 1
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 1087)) {
            try context.draw(svg, limits: limits)
        }
    }
}
#endif
