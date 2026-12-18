// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing

@testable import SwiftDraw

struct CGRasterWorkTests {

    /// The smallest work limit, within a few percent, that lets the drawing become a PDF.
    private func work(_ body: String) throws -> Int {
        let svg = try #require(SVG(xml: #"<svg width="1000" height="1000">\#(body)</svg>"#))
        var low = 1
        var high = SVG.Limits.untrusted.maxWork * 64
        var limits = SVG.Limits.untrusted
        while Double(high) / Double(low) > 1.05 {
            let middle = Int((Double(low) * Double(high)).squareRoot().rounded(.up))
            limits.maxWork = middle
            if (try? svg.pdfData(limits: limits)) != nil { high = middle } else { low = middle }
        }
        return high
    }

    /// `count` circles whose centers differ by a fraction of a pixel.
    private static func circles(_ count: Int) -> String {
        (0..<count).map {
            "M\(490 + Double($0 % 97) / 97) \(500 + Double($0 % 89) / 89)a10 10 0 1 0 20 0a10 10 0 1 0-20 0"
        }
        .joined()
    }

    private static func walk(_ count: Int, step: Int) -> String {
        "M0 500L"
            + (1...count).map { "\(Double($0 * 1000) / Double(count)) \(400 + $0 * step % 211)" }.joined(separator: " ")
    }

    // Each of these kept Core Graphics busy for a minute or more, though none has over 20,000 segments.
    @Test(
        arguments: [
            #"<path d="\#(circles(4_000))"/>"#,
            #"<path fill="none" stroke="red" stroke-width="3" d="\#(circles(4_000))"/>"#,
            #"<path clip-path="url(#c)" d="M0 0H1000V1000"/><clipPath id="c"><path d="\#(circles(4_000))"/></clipPath>"#,
            """
            <linearGradient id="g"><stop stop-color="red"/><stop offset="1"/></linearGradient>
            <path stroke="url(#g)" stroke-width="3" fill="none" d="\(circles(4_000))"/>
            """,
            """
            <linearGradient id="g" gradientUnits="userSpaceOnUse"><stop stop-color="red"/><stop offset="1"/></linearGradient>
            <path stroke="url(#g)" stroke-dasharray=".001" stroke-linecap="round" d="M500 500h4"/>
            """,
        ]
    )
    func manyOverlappingEdgesExceedTheWorkLimit(_ body: String) throws {
        let svg = try #require(SVG(xml: #"<svg width="1000" height="1000">\#(body)</svg>"#))
        let error = SVG.LimitError(resource: .work, limit: SVG.Limits.untrusted.maxWork)
        #expect(throws: error) { _ = try svg.pdfData(limits: .untrusted) }
        let context = try #require(
            CGContext(
                data: nil,
                width: 1000,
                height: 1000,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        #expect(throws: error) { try context.draw(svg, limits: .untrusted) }
    }

    // A line is cut into dashes next to each other, which hardly overlap.
    @Test(arguments: ["500", "500.01", "900"])
    func dashesAlongALineCostLittle(_ y: String) throws {
        let line = ##"<path stroke="red" stroke-dasharray=".5 .25" d="M0 500L1000 \##(y)"/>"##
        #expect(try work(line) < 20_000)
    }

    @Test
    func shapesApartCostLittle() throws {
        // 50,000 elements, which are charged one unit each
        let squares = (0..<10_000).map { "M\($0 % 100 * 10) \($0 / 100 * 10)h9v9h-9z" }.joined()
        #expect(try work(#"<path d="\#(squares)"/>"#) < 150_000)
        #expect(try work(#"<path d="\#(squares)" fill="none" stroke="red"/>"#) < 500_000)
    }

    @Test
    func costOfALongPolylineGrowsWithItsLines() throws {
        func line(_ count: Int) -> String {
            #"<path fill="none" stroke="red" stroke-width="3" d="\#(Self.walk(count, step: 131))"/>"#
        }
        let ratio = try Double(work(line(8_000))) / Double(work(line(2_000)))
        #expect(ratio.isApproximately(4, tolerance: 0.6))
    }

    @Test
    func hiddenEdgesCostNothing() throws {
        let hidden = #"<path transform="translate(3000)" d="\#(Self.circles(1_000))"/>"#
        #expect(try work(hidden) < 10_000)
        #expect(try work(hidden.replacingOccurrences(of: "3000", with: "0")) > 1_000_000)
    }
}
#endif
