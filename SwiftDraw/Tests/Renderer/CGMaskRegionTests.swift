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

    @Test
    func exactCropRequiresOnlyContainedFillsAndDeviceAlignedEdges() {
        let region = CGRect(x: 0, y: 0, width: 200, height: 100)
        let clip = Command.setClip(path: CGPath(rect: region, transform: nil), rule: .winding)
        let object = CGAffineTransform(a: 76, b: 0, c: 0, d: 84, tx: 91, ty: 16)
        let base = CGRect(x: 0, y: 0, width: 1, height: 1)
        let color = Command.setFill(color: CGColor(gray: 1, alpha: 1))
        let fill = Command.fill(CGPath(rect: base, transform: nil), rule: .winding)
        let inner = CGPath(ellipseIn: base.insetBy(dx: 0.25, dy: 0.25), transform: nil)
        let prefix: [Command] = [.pushState, clip, .pushState, .concatenate(transform: object), color, fill]
        let suffix: [Command] = [.popState, .popState]
        let commands = prefix + [color, .fill(inner, rule: .winding)] + suffix
        let toDevice = CGAffineTransform(a: 2, b: 0, c: 0, d: -2, tx: 0, ty: 232)
        let expected = CGRect(x: 182, y: 32, width: 152, height: 168)
        #expect(CGRenderer.alignedMaskBounds(commands, toDevice: toDevice) == expected)
        let shifted = toDevice.translatedBy(x: 0.25, y: 0)
        #expect(CGRenderer.alignedMaskBounds(commands, toDevice: shifted) == nil)
        let rotated = toDevice.rotated(by: .pi / 6)
        #expect(CGRenderer.alignedMaskBounds(commands, toDevice: rotated) == nil)

        let outside = CGPath(rect: base.offsetBy(dx: 0.2, dy: 0), transform: nil)
        let sibling = prefix + [color, .fill(outside, rule: .winding)] + suffix
        #expect(CGRenderer.alignedMaskBounds(sibling, toDevice: toDevice) == nil)
        let stroked = prefix + [.setLine(width: 1), .stroke(inner)] + suffix
        #expect(CGRenderer.alignedMaskBounds(stroked, toDevice: toDevice) == nil)
        let nested = prefix + [.pushState, .popState] + suffix
        #expect(CGRenderer.alignedMaskBounds(nested, toDevice: toDevice) == nil)
        #expect(CGRenderer.alignedMaskBounds(commands + commands, toDevice: toDevice) == nil)
    }

    @Test
    func userSpaceCropRequiresASingleRectangleAndAnAlignedIntersection() {
        let region = CGRect(x: 0, y: 0, width: 56, height: 16)
        let base = CGRect(x: 0, y: 0, width: 112, height: 16)
        let clip = Command.setClip(path: CGPath(rect: region, transform: nil), rule: .winding)
        let color = Command.setFill(color: CGColor(gray: 1, alpha: 1))
        let fill = Command.fill(CGPath(rect: base, transform: nil), rule: .winding)
        let commands: [Command] = [.pushState, clip, color, fill, .popState]
        let toDevice = CGAffineTransform(a: 4, b: 0, c: 0, d: -4, tx: 32, ty: 96)
        let expected = CGRect(x: 32, y: 32, width: 224, height: 64)
        #expect(CGRenderer.alignedMaskBounds(commands, toDevice: toDevice) == expected)
        let shifted = toDevice.translatedBy(x: 0.125, y: 0)
        #expect(CGRenderer.alignedMaskBounds(commands, toDevice: shifted) == nil)
        let rotated = toDevice.rotated(by: .pi / 6)
        #expect(CGRenderer.alignedMaskBounds(commands, toDevice: rotated) == nil)

        let away = Command.fill(CGPath(rect: base.offsetBy(dx: 70, dy: 0), transform: nil), rule: .winding)
        let oval = Command.fill(CGPath(ellipseIn: base, transform: nil), rule: .winding)
        let curve = Command.setClip(path: CGPath(ellipseIn: region, transform: nil), rule: .winding)
        #expect(CGRenderer.alignedMaskBounds([.pushState, clip, color, away, .popState], toDevice: toDevice) == nil)
        #expect(CGRenderer.alignedMaskBounds([.pushState, clip, color, oval, .popState], toDevice: toDevice) == nil)
        #expect(CGRenderer.alignedMaskBounds([.pushState, curve, color, fill, .popState], toDevice: toDevice) == nil)
        let sibling: [Command] = [.pushState, clip, color, fill, color, oval, .popState]
        #expect(CGRenderer.alignedMaskBounds(sibling, toDevice: toDevice) == nil)
    }

    private func renderPDF(_ xml: String, width: Int, height: Int, scale: Int) throws -> CGContext {
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let size = CGSize(width: width * 2, height: height * 2)
        let data = try svg.pdfData(size: size, limits: .untrusted)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let context = try #require(
            CGContext(
                data: nil,
                width: width * scale,
                height: height * scale,
                bitsPerComponent: 8,
                bytesPerRow: width * scale * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.interpolationQuality = .high
        context.scaleBy(x: CGFloat(scale) / 2, y: CGFloat(scale) / 2)
        context.drawPDFPage(page)
        return context
    }

    @Test(arguments: [1, 2, 3])
    func userSpaceMaskRetainsTheHardEdgeOfANestedViewportInPDF(scale: Int) throws {
        let xml = """
            <svg width="256" height="144">
                <svg x="16" y="96" width="224" height="32" viewBox="0 0 112 16">
                    <mask id="half" maskUnits="userSpaceOnUse" x="0" y="0" width="50%" height="100%">
                        <rect width="112" height="16" fill="white"/>
                    </mask>
                    <rect width="112" height="16" mask="url(#half)"/>
                </svg>
            </svg>
            """
        let context = try renderPDF(xml, width: 256, height: 144, scale: scale)
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * context.bytesPerRow + x * 4 + 3] }
        #expect(alpha(16 * scale, 112 * scale) == 255)
        #expect(alpha(128 * scale - 1, 112 * scale) == 255)
        #expect(alpha(128 * scale, 112 * scale) == 0)
        #expect(alpha(72 * scale, 96 * scale) == 255)
        #expect(alpha(72 * scale, 128 * scale - 1) == 255)
    }

    @Test(arguments: [1, 2, 3])
    func insetRingRetainsAllFourEdgesInPDF(scale: Int) throws {
        let xml = """
            <svg width="320" height="116">
                \(ring)
                <rect x="91" y="16" width="76" height="84" fill="#14756b" opacity=".8" mask="url(#cut)"/>
            </svg>
            """
        let context = try renderPDF(xml, width: 320, height: 116, scale: scale)
        let width = 320 * scale
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * width + x) * 4 + 3] }
        #expect(alpha(91 * scale, 58 * scale) == 204)
        #expect(alpha(167 * scale - 1, 58 * scale) == 204)
        #expect(alpha(129 * scale, 16 * scale) == 204)
        #expect(alpha(129 * scale, 100 * scale - 1) == 204)
        #expect(alpha(129 * scale, 58 * scale) == 0)
        #expect(alpha(129 * scale, 100 * scale) == 0)
    }
}
#endif
