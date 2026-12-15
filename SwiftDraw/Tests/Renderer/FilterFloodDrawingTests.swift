// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

struct FilterFloodDrawingTests {
    // A rule straddling a pixel boundary may not cover either pixel centre.
    // Compare with the same rectangle, including both fractional edges, at each scale.
    @Test(arguments: [1, 2, 3])
    func narrowFloodKeepsTheCoverageOfItsSubregion(scale: Int) throws {
        let width: Double = scale == 1 ? 0.5 : 0.25
        let rule = #"x="\#(11 - width / 2)" y="3" width="\#(width)" height="10""#
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="72" height="16">
                  <filter id="region" filterUnits="userSpaceOnUse" \(rule)>
                    <feFlood flood-color="red"/>
                  </filter>
                  <filter id="primitive" filterUnits="userSpaceOnUse" x="0" y="0" width="24" height="16">
                    <feFlood flood-color="red" \(rule)/>
                  </filter>
                  <rect width="24" height="16" fill="blue" filter="url(#region)"/>
                  <rect width="24" height="16" transform="translate(24 0)" filter="url(#primitive)"/>
                  <rect \(rule) fill="red" transform="translate(48 0)"/>
                </svg>
                """,
            limits: .untrusted
        )
        for context in try render(svg, scale: scale) {
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            func row(_ offset: Int) -> [UInt8] {
                let start = bytes + context.bytesPerRow * 8 * scale + 4 * offset * scale
                return Array(UnsafeBufferPointer(start: start, count: 4 * 24 * scale))
            }
            let expected = row(48)
            for x in [11 * scale - 1, 11 * scale] {
                let alpha = expected[4 * x + 3]
                #expect((32...128).contains(alpha))
                #expect(expected[4 * x] == alpha)
            }
            #expect(row(0) == expected)
            #expect(row(24) == expected)
        }
    }

    @Test
    func transformedFloodRespectsItsFilterRegionClipAndGroupOpacity() throws {
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="128" height="64">
                  <filter id="f" x=".125" y=".125" width=".5" height=".5" primitiveUnits="objectBoundingBox">
                    <feFlood x=".25" y="0" width=".75" height=".75" flood-color="seagreen" flood-opacity=".5"/>
                  </filter>
                  <clipPath id="edge"><rect x="6" y="10" width="40" height="32"/></clipPath>
                  <g transform="translate(8 4) skewX(22)" opacity=".6" clip-path="url(#edge)">
                    <rect width="48" height="48" fill="red" filter="url(#f)"/>
                  </g>
                  <g transform="translate(72 4) skewX(22)" opacity=".6" clip-path="url(#edge)">
                    <rect x="12" y="6" width="18" height="24" fill="seagreen" fill-opacity=".5"/>
                  </g>
                </svg>
                """,
            limits: .untrusted
        )
        for context in try render(svg, scale: 2) {
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            let stride = context.bytesPerRow
            var error = 0, painted = 0
            for y in 0..<context.height {
                for x in 0..<stride / 2 {
                    let pixel = Int(bytes[y * stride + x])
                    let control = Int(bytes[y * stride + x + stride / 2])
                    if x % 4 == 3, control > 70 { painted += 1 }
                    error = max(error, abs(pixel - control))
                }
            }
            #expect(painted > 1300)
            #expect(error <= 2)
        }
    }

    @Test(arguments: [false, true])
    func aMaskAnEmptyRegionAndAnIntermediateFloodKeepTheirSemantics(disabled: Bool) throws {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="96" height="24" fill="red">
              <mask id="left"><rect width="12" height="24" fill="white"/></mask>
              <filter id="f"><feFlood flood-color="lime"/></filter>
              <filter id="empty"><feFlood x="100" width="12" flood-color="lime"/></filter>
              <filter id="chain">
                <feFlood flood-color="lime"/>
                <feComposite in2="SourceGraphic" operator="in"/>
              </filter>
              <rect width="24" height="24" filter="url(#f)" mask="url(#left)"/>
              <rect x="32" width="24" height="24" filter="url(#empty)"/>
              <circle cx="76" cy="12" r="10" filter="url(#chain)"/>
            </svg>
            """
        let svg = try SVG(parsingXML: xml, options: disabled ? .disableFilters : .default, limits: .untrusted)
        for context in try render(svg, scale: 1) {
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            func pixel(_ x: Int, _ y: Int) -> [UInt8] {
                let start = bytes + context.bytesPerRow * y + 4 * x
                return Array(UnsafeBufferPointer(start: start, count: 4))
            }
            let red: [UInt8] = [255, 0, 0, 255], green: [UInt8] = [0, 255, 0, 255]
            #expect(pixel(6, 12) == (disabled ? red : green))
            #expect(pixel(20, 12) == [0, 0, 0, 0])
            #expect(pixel(40, 12) == (disabled ? red : [0, 0, 0, 0]))
            #expect(pixel(76, 12) == (disabled ? red : green))
            #expect(pixel(67, 3) == [0, 0, 0, 0])
        }
    }

    @Test
    func standaloneFloodHasNoFilterBitmapButStillChargesPaint() throws {
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="256" height="256">
                  <filter id="f" x="0" y="0" width="1" height="1">
                    <feGaussianBlur stdDeviation="5"/>
                    <feFlood flood-color="lime"/>
                  </filter>
                  <rect width="256" height="256" filter="url(#f)"/>
                </svg>
                """,
            limits: .untrusted
        )
        let context = try CGContextTilingTests.makeContext(width: 256, height: 256)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 0
        limits.maxSurfacePixels = 0
        try context.draw(svg, in: CGRect(origin: .zero, size: svg.size), limits: limits)
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        #expect(bytes[1] == 255)
        limits.maxWork = 100
        #expect(throws: SVG.LimitError(resource: .work, limit: 100)) {
            try context.draw(svg, in: CGRect(origin: .zero, size: svg.size), limits: limits)
        }
    }

    private func render(_ svg: SVG, scale: Int) throws -> [CGContext] {
        let width = Int(svg.size.width) * scale, height = Int(svg.size.height) * scale
        let size = CGSize(width: width, height: height)
        let direct = try CGContextTilingTests.makeContext(width: width, height: height)
        try direct.draw(svg, in: CGRect(origin: .zero, size: size), limits: .untrusted)
        let data = try svg.pdfData(size: size, limits: .untrusted)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let replay = try CGContextTilingTests.makeContext(width: width, height: height)
        replay.drawPDFPage(page)
        return [direct, replay]
    }
}
#endif
