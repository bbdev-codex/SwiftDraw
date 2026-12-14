// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

struct FilterMorphologyDrawingTests {
    @Test(arguments: ["erode", "dilate"])
    func pdfOversamplingPreservesFractionalRadius(operation: String) throws {
        // At 2×, 2.25 user units give a 4.5-pixel radius. Four whole pixels
        // should leave both green edges exactly aligned with the red square.
        let start = operation == "erode" ? 3 : 7
        let side = 20 - 2 * start
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20">
              <filter id="f" x="0" y="0" width="20" height="20" filterUnits="userSpaceOnUse">
                <feMorphology operator="\(operation)" radius="2.25"/>
              </filter>
              <rect x="5" y="5" width="10" height="10" fill="red"/>
              <rect x="\(start)" y="\(start)" width="\(side)" height="\(side)" fill="lime" filter="url(#f)"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let size = CGSize(width: 40, height: 40)
        let direct = try CGContextTilingTests.makeContext(width: 40, height: 40)
        try direct.draw(svg, in: CGRect(origin: .zero, size: size), limits: .untrusted)
        let data = try svg.pdfData(size: size, limits: .untrusted)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let replay = try CGContextTilingTests.makeContext(width: 40, height: 40)
        replay.drawPDFPage(page)

        for context in [direct, replay] {
            let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            for (x, y) in [(10, 20), (29, 20), (20, 10), (20, 29)] {
                let edge = pixels + y * context.bytesPerRow + x * 4
                #expect(edge[0] < 10)
                #expect(edge[1] > 245)
                #expect(edge[3] == 255)
            }
            for (x, y) in [(9, 20), (30, 20), (20, 9), (20, 30)] {
                #expect(pixels[y * context.bytesPerRow + x * 4 + 3] < 10)
            }
        }
    }
}
#endif
