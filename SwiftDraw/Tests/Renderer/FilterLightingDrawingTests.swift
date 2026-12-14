// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing
import SwiftDraw

struct FilterLightingDrawingTests {
    private func image(_ attributes: String = "") throws -> SVG {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="48" height="16">
              <filter id="f" x="0" y="0" width="16" height="16" filterUnits="userSpaceOnUse">
                <feDiffuseLighting lighting-color="#00ff00" \(attributes)>
                  <feDistantLight elevation="90"/>
                </feDiffuseLighting>
              </filter>
              <rect width="16" height="16" fill="blue" filter="url(#f)"/>
              <rect x="32" width=".125" height="16" fill="red"/>
            </svg>
            """
        return try SVG(parsing: Data(xml.utf8), limits: .untrusted)
    }

    @Test(arguments: [false, true])
    func chargesKernelAndSurfacesBeforeShading(explicit: Bool) throws {
        let svg = try image(explicit ? #"kernelUnitLength="1.5 2""# : "")
        let context = try CGContextTilingTests.makeContext(width: 48, height: 16)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = (explicit ? 48 : 16) * 16 * 16
        limits.maxSurfacePixels = 3 * 16 * 16
        try context.draw(svg, limits: limits)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: limits.maxFilterWork)) {
            try context.draw(svg, limits: limits)
        }
        limits.maxFilterWork += 1
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 767)) {
            try context.draw(svg, limits: limits)
        }
    }

    @Test
    func missingLightIsTransparent() throws {
        let xml = """
            <svg width="16" height="16">
              <filter id="f"><feDiffuseLighting><desc>Missing light</desc></feDiffuseLighting></filter>
              <rect width="16" height="16" fill="blue" filter="url(#f)"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        try context.draw(svg, limits: .untrusted)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 8 * context.bytesPerRow
        #expect(row[8 * 4 + 3] == 0)
    }

    @Test
    func pdfPreservesAdjacentVectorDetail() throws {
        let pdf = try image().pdfData(limits: .untrusted)
        let provider = try #require(CGDataProvider(data: pdf as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let context = try CGContextTilingTests.makeContext(width: 48 * 16, height: 16 * 16)
        context.scaleBy(x: 16, y: 16)
        context.drawPDFPage(page)
        let row = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 8 * 16 * context.bytesPerRow
        #expect(row[8 * 16 * 4 + 1] > 240)
        #expect(row[8 * 16 * 4 + 2] < 10)
        // The adjacent path is one eighth of a user unit. At 16x zoom this should
        // give two solid red pixels with fully transparent neighbours.
        let line = row + 32 * 16 * 4
        #expect(line[-1] == 0)
        #expect(line[0] > 240)
        #expect(line[3] == 255)
        #expect(line[4] > 240)
        #expect(line[7] == 255)
        #expect(line[11] == 0)
    }
}
#endif
