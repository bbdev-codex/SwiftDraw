// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing
import SwiftDraw

struct SVGReferenceRenderingTests {
    @Test(arguments: ["other-document.svg", "https://example.invalid/icons.svg", "file:///unavailable.svg"])
    func externalReferencesCannotSelectLocalShapesOrPaint(_ reference: String) throws {
        let source = """
            <svg width="48" height="16">
              <defs>
                <rect id="shape" width="16" height="16" fill="blue"/>
                <linearGradient id="paint"><stop offset="0" stop-color="red"/></linearGradient>
              </defs>
              <rect width="48" height="16" fill="white"/>
              <use href="#shape"/>
              <use href="\(reference)#shape" x="16"/>
              <rect x="32" width="16" height="16" fill="url(\(reference)#paint) #00ff00"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(source.utf8), limits: .untrusted, diagnostics: { _ in })
        let context = try CGContextTilingTests.makeContext(width: 48, height: 16)
        try context.draw(svg, limits: .untrusted)
        let data = try #require(context.data)
        let bytes = UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * context.height)
        func pixel(_ x: Int) -> [UInt8] {
            let start = 8 * context.bytesPerRow + 4 * x
            return Array(bytes[start..<(start + 4)])
        }
        #expect(pixel(8) == [0, 0, 255, 255])
        #expect(pixel(24) == [255, 255, 255, 255])
        #expect(pixel(40) == [0, 255, 0, 255])
    }
}
#endif
