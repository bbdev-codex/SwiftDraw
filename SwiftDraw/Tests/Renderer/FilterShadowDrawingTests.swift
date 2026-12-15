// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing

@testable import SwiftDraw

struct FilterShadowDrawingTests {
    @Test(arguments: [1, 2, 3])
    func hardShadowMatchesTwoVectorFillsAtEveryEdge(scale: Int) throws {
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="192" height="96" fill="#16a58c">
                  <rect width="192" height="96" fill="#152e41"/>
                  <rect x="16" y="16" width="48" height="48" style="filter:drop-shadow(8px 12px #f59c55)"/>
                  <rect x="120" y="28" width="48" height="48" fill="#f59c55"/>
                  <rect x="112" y="16" width="48" height="48"/>
                </svg>
                """,
            limits: .untrusted
        )
        for context in try render(svg, scale: scale) {
            try compareHalves(context)
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            func pixel(_ x: Int, _ y: Int) -> [UInt8] {
                let start = bytes + (y * context.bytesPerRow + x * 4) * scale
                return Array(UnsafeBufferPointer(start: start, count: 4))
            }
            let shadow: [UInt8] = [245, 156, 85, 255]
            #expect(pixel(63, 48) == [22, 165, 140, 255])
            #expect(pixel(64, 48) == shadow)
            #expect(pixel(70, 48) == shadow)
            #expect(pixel(25, 74) == shadow)
            #expect(pixel(72, 48) == [21, 46, 65, 255])
        }
    }

    @Test(arguments: [1, 2, 3])
    func evenOddShadowUsesTheResolvedOffsetAndFloodAlpha(scale: Int) throws {
        let path = #"d="M16 16H64V64H16Z M28 28H52V52H28Z""#
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="192" height="96" fill="red" fill-rule="evenodd">
                  <filter id="f" x="-.5" y="-.5" width="2" height="2" primitiveUnits="objectBoundingBox"
                          color-interpolation-filters="sRGB">
                    <feDropShadow dx="-.125" dy=".09375" stdDeviation="0 0" flood-color="blue" flood-opacity=".5"/>
                  </filter>
                  <path \(path) transform="translate(4 2)" filter="url(#f)"/>
                  <g transform="translate(100 2)">
                    <path \(path) fill="blue" fill-opacity=".5" transform="translate(-6 4.5)"/>
                    <path \(path)/>
                  </g>
                </svg>
                """,
            limits: .untrusted
        )
        for context in try render(svg, scale: scale) {
            try compareHalves(context)
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            func alpha(_ x: Int, _ y: Int) -> UInt8 {
                bytes[(y * context.bytesPerRow + x * 4) * scale + 3]
            }
            #expect(alpha(24, 42) == 255)
            #expect(alpha(44, 42) == 0)
            #expect((127...128).contains(alpha(54, 42)))
        }
    }

    @Test(arguments: [
        #"<rect width="48" height="48" filter="drop-shadow(4 3)" fill-opacity=".5"/>"#,
        #"<rect width="48" height="48" filter="drop-shadow(4 3)" stroke="red"/>"#,
        #"<rect width="48" height="48" filter="drop-shadow(4 3)" shape-rendering="crispEdges"/>"#,
        #"<rect width="48" height="48" filter="drop-shadow(30 0)"/>"#,
        #"<rect width="48" height="48" filter="drop-shadow(4 3) blur(1)"/>"#,
        #"<g filter="drop-shadow(4 3)"><rect width="48" height="48"/><circle cx="48" cy="32" r="8"/></g>"#,
        ##"<g clip-path="url(#c)"><rect width="48" height="48" filter="drop-shadow(4 3)"/></g>"##,
        ##"<rect width="48" height="48" filter="drop-shadow(4 3)" mask="url(#m)"/>"##,
    ])
    func complexOrClippedSourceRetainsItsShadowFilter(_ body: String) throws {
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="80" height="80">
                  <clipPath id="c"><circle cx="24" cy="24" r="21"/></clipPath>
                  <mask id="m"><rect width="24" height="24" fill="white"/></mask>
                  \(body)
                </svg>
                """,
            limits: .untrusted
        )
        #expect(hasShadowFilter(svg))
    }

    @Test(arguments: [
        #"<feDropShadow stdDeviation="0 1" dx="4" dy="3"/>"#,
        #"<feDropShadow stdDeviation="0" dx="4" dy="3" in="SourceAlpha"/>"#,
        #"<feDropShadow stdDeviation="0" dx="4" dy="3" x="26" width="14"/>"#,
        #"<feDropShadow stdDeviation="0" dx="4" dy="3"/><feOffset dx="1"/>"#,
    ])
    func otherPrimitivesRetainTheirInputAndSubregion(_ primitive: String) throws {
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="80" height="80">
                  <filter id="f" x="0" y="0" width="80" height="80" filterUnits="userSpaceOnUse"
                          color-interpolation-filters="sRGB">\(primitive)</filter>
                  <rect x="16" y="16" width="48" height="48" filter="url(#f)"/>
                </svg>
                """,
            limits: .untrusted
        )
        #expect(hasShadowFilter(svg))
    }

    @Test(arguments: [1, -1])
    func smallOffsetAtALargeCoordinateCannotEscapeTheFilter(_ dx: Int) throws {
        // The Float used by the portable model absorbs a single point here.
        // Core Graphics applies the translation in the destination's precision.
        let origin = dx > 0 ? 16_777_216 : 16_777_264
        let svg = try SVG(
            parsingXML: """
                <svg xmlns="http://www.w3.org/2000/svg" width="96" height="96">
                  <filter id="f" filterUnits="userSpaceOnUse" x="\(origin)" y="0" width="48" height="96"
                          color-interpolation-filters="sRGB">
                    <feDropShadow dx="\(dx)" dy="4" stdDeviation="0" flood-color="red"/>
                  </filter>
                  <rect x="\(origin)" y="16" width="48" height="48" transform="translate(-\(origin) 0)"
                        filter="url(#f)"/>
                </svg>
                """,
            limits: .untrusted
        )
        #expect(hasShadowFilter(svg))
    }

    @Test
    func bothCopiesChargeDrawingWorkAndCommands() throws {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="320" height="320">
              <rect x="32" y="32" width="240" height="240" filter="drop-shadow(8 12 red)"/>
            </svg>
            """
        let source = try SVG(parsingXML: xml, options: .disableFilters, limits: .untrusted)
        let shadow = try SVG(parsingXML: xml, limits: .untrusted)
        #expect(!hasShadowFilter(shadow))
        #expect(shadow.commands.count > source.commands.count)
        let context = try CGContextTilingTests.makeContext(width: 320, height: 320)
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 0
        limits.maxFilterWork = 0
        // One fill covers 57,600 pixels (112 work units), two exceed this budget.
        limits.maxWork = 160
        try context.draw(source, limits: limits)
        #expect(throws: SVG.LimitError(resource: .work, limit: 160)) {
            try context.draw(shadow, limits: limits)
        }
        limits.maxWork = SVG.Limits.untrusted.maxWork
        limits.maxCommands = shadow.commands.count - 1
        #expect(throws: SVG.LimitError(resource: .commands, limit: limits.maxCommands)) {
            _ = try SVG(parsingXML: xml, limits: limits)
        }
    }

    private func hasShadowFilter(_ svg: SVG) -> Bool {
        svg.commands.contains {
            guard case .pushFilterLayer(let filter) = $0 else { return false }
            return filter.effects.contains(.merge)
        }
    }

    // The page stays at twice the natural size while the output backing scale changes.
    // At 1x, a previously oversampled filter bitmap was reduced fourfold and rang at its edges.
    private func render(_ svg: SVG, scale: Int) throws -> [CGContext] {
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 0
        limits.maxFilterWork = 0
        let width = Int(svg.size.width) * scale, height = Int(svg.size.height) * scale
        let direct = try CGContextTilingTests.makeContext(width: width, height: height)
        let base = direct.ctm
        direct.translateBy(x: 0, y: CGFloat(height))
        direct.scaleBy(x: 1, y: -1)
        try direct.draw(svg, in: CGRect(x: 0, y: 0, width: width, height: height), baseCTM: base, limits: limits)
        let pageSize = CGSize(width: svg.size.width * 2, height: svg.size.height * 2)
        let data = try svg.pdfData(size: pageSize, limits: limits)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let replay = try CGContextTilingTests.makeContext(width: width, height: height)
        replay.scaleBy(x: CGFloat(scale) / 2, y: CGFloat(scale) / 2)
        replay.drawPDFPage(page)
        return [direct, replay]
    }

    private func compareHalves(_ context: CGContext) throws {
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let count = context.width * 2
        for row in 0..<context.height {
            let start = bytes + row * context.bytesPerRow
            let actual = UnsafeBufferPointer(start: start, count: count)
            let control = UnsafeBufferPointer(start: start + count, count: count)
            if !actual.elementsEqual(control) {
                Issue.record("Shadow differs from ordinary vector fills at row \(row)")
                return
            }
        }
    }
}
#endif
