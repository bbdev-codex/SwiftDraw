// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing
@testable import SwiftDraw

struct CGCompositingTests {
    private func pixel(_ svg: SVG, _ x: Int, _ y: Int, pdf: Bool = false) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        if pdf {
            let data = try svg.pdfData(limits: .untrusted)
            let provider = try #require(CGDataProvider(data: data as CFData))
            let document = try #require(CGPDFDocument(provider))
            let page = try #require(document.page(at: 1))
            context.translateBy(x: -CGFloat(x), y: 1 + CGFloat(y) - svg.size.height)
            context.drawPDFPage(page)
        } else {
            context.translateBy(x: -CGFloat(x), y: 1 + CGFloat(y))
            context.scaleBy(x: 1, y: -1)
            CGRenderer(context: context).perform(svg.commands)
        }
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 4))
    }

    private func expectColor(
        _ value: [UInt8],
        _ target: [Int],
        tolerance: Int = 1,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(value.count == target.count, sourceLocation: sourceLocation)
        #expect(
            zip(value, target).allSatisfy { abs(Int($0) - $1) <= tolerance },
            "Expected \(target), got \(value)",
            sourceLocation: sourceLocation
        )
    }

    @Test(arguments: [false, true])
    func cssBackgroundFillsViewportBeforeArtwork(pdf: Bool) throws {
        let xml = """
            <svg width="100" height="60" viewBox="-5 -5 10 10" style="background:red">
              <style>svg { background-color: #0000ff80 !important }</style>
              <rect x="-5" y="-5" width="5" height="10" fill="lime"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        try expectColor(pixel(svg, 1, 5, pdf: pdf), [0, 0, 128, 128])
        try expectColor(pixel(svg, 98, 50, pdf: pdf), [0, 0, 128, 128])
        try expectColor(pixel(svg, 35, 25, pdf: pdf), [0, 255, 0, 255])
        try expectColor(pixel(svg, 65, 25, pdf: pdf), [0, 0, 128, 128])
    }

    @Test
    func backgroundIsCSSOnlyAndResolvesCurrentColor() throws {
        let markup = [
            ("background-color='red'", [0, 0, 0, 0]),
            ("style='background:#00f;background-color:transparent'", [0, 0, 0, 0]),
            ("style='background-color:blue;background:currentColor;color:lime'", [0, 255, 0, 255]),
            ("style='background-color:red;background-color:invalid'", [255, 0, 0, 255]),
            ("style='background-color:red;display:none'", [0, 0, 0, 0]),
        ]
        for (attribute, expected) in markup {
            let xml = "<svg width='10' height='10' \(attribute)><g style='background:blue'/></svg>"
            let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
            try expectColor(pixel(svg, 3, 3), expected)
        }
    }
}
#endif
