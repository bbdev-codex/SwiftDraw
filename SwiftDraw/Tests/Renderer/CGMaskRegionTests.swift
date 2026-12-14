// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing
@testable import SwiftDraw

struct CGMaskRegionTests {
    private typealias Command = RendererCommand<CGTypes>

    @Test
    func croppingRequiresOneEnclosingClip() {
        let rect = CGRect(x: 3, y: 4, width: 9, height: 14)
        let clip = Command.setClip(path: CGPath(rect: rect, transform: nil), rule: .winding)
        let one: [Command] = [.pushState, clip, .pushState, .popState, .popState]
        #expect(CGRenderer.enclosingMaskClip(one) == rect)
        #expect(CGRenderer.enclosingMaskClip(one + one) == nil)
        #expect(CGRenderer.enclosingMaskClip([.pushState, .scale(sx: 2, sy: 3), clip, .popState]) == nil)
        #expect(CGRenderer.enclosingMaskClip([.pushState, clip, .pushState, .popState]) == nil)
        #expect(CGRenderer.enclosingMaskClip([]) == nil)
    }

    private let ring = """
        <mask id="cut" maskContentUnits="objectBoundingBox">
          <rect width="1" height="1" fill="white"/>
          <circle cx=".5" cy=".5" r=".25" fill="black"/>
        </mask>
        """

    @Test
    func smallMasksReuseSurfaceBudgetAcrossAWidePage() throws {
        let xml = """
            <svg width="512" height="256">
                \(ring)
                <rect x="24" y="24" width="24" height="24" mask="url(#cut)"/>
                <rect x="180" y="72" width="24" height="24" mask="url(#cut)"/>
                <rect x="410" y="55" width="24" height="24" mask="url(#cut)"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        var limits = SVG.Limits.untrusted
        // A full-page 2× mask would consume 524,288 pixels for each of these 24-point marks.
        limits.maxSurfacePixels = 32_768
        #expect(try !svg.pdfData(limits: limits).isEmpty)
        limits.maxSurfacePixels = 128
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 128)) {
            try svg.pdfData(limits: limits)
        }
    }

    @Test
    func repeatedMasksAlsoChargeCumulativeSamplingWork() throws {
        let rectangle = #"<rect width="100" height="100" mask="url(#cut)"/>"#
        let single = Data("<svg width='100' height='100'>\(ring)\(rectangle)</svg>".utf8)
        let pair = Data("<svg width='100' height='100'>\(ring)\(rectangle)\(rectangle)</svg>".utf8)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4_000
        // Each 200 × 200 soft mask costs 2,501 units, even when surface capacity can be reused.
        #expect(try !SVG(parsing: single).pdfData(limits: limits).isEmpty)
        #expect(throws: SVG.LimitError(resource: .work, limit: 4_000)) {
            try SVG(parsing: pair).pdfData(limits: limits)
        }
    }

    @Test(arguments: [false, true])
    func clippedRingsKeepTheirHolesAndEdgesAtThumbnailScale(pdf: Bool) throws {
        let xml = """
            <svg width="960" height="540">
                \(ring)
                <rect width="76" height="84" fill="#18365b" opacity=".8" mask="url(#cut)"/>
                <mask id="away" maskUnits="userSpaceOnUse" x="1100" width="50" height="50">
                    <rect width="1200" height="300" fill="white"/>
                </mask>
                <rect x="100" width="40" height="40" fill="red" mask="url(#away)"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let context = try #require(
            CGContext(
                data: nil,
                width: 960,
                height: 540,
                bitsPerComponent: 8,
                bytesPerRow: 3840,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.interpolationQuality = .high
        if pdf {
            let data = try svg.pdfData(size: CGSize(width: 1920, height: 1080), limits: .untrusted)
            let provider = try #require(CGDataProvider(data: data as CFData))
            let document = try #require(CGPDFDocument(provider))
            let page = try #require(document.page(at: 1))
            context.scaleBy(x: 0.5, y: 0.5)
            context.drawPDFPage(page)
        } else {
            context.translateBy(x: 0, y: 540)
            context.scaleBy(x: 1, y: -1)
            try context.draw(svg, limits: .untrusted)
        }
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * 960 + x) * 4 + 3] }
        #expect(alpha(10, 10) == 204)
        #expect(alpha(38, 42) == 0)
        #expect(alpha(75, 20) >= 170)
        #expect(alpha(20, 83) >= 170)
        #expect(alpha(76, 20) == 0)
        #expect(alpha(20, 84) == 0)
        #expect(alpha(120, 20) == 0)
    }
}
#endif
