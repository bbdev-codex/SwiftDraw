// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct SVGCheckedDrawingTests {
    private let rect = #"<rect width="16" height="16" fill="red"/>"#

    private func image(_ body: String) throws -> SVG {
        try #require(SVG(xml: #"<svg width="16" height="16">\#(body)</svg>"#))
    }

    private static func bitmap() throws -> CGContext {
        try #require(
            CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
    }

    @Test
    func chargesOutputInClippedDevicePixels() throws {
        let ctx = try Self.bitmap()
        let svg = try image(rect)
        ctx.scaleBy(x: 2, y: 2)
        ctx.clip(to: CGRect(x: 0, y: 0, width: 8, height: 16))
        var limits = SVG.Limits.untrusted
        limits.maxOutputPixels = 16 * 32
        try ctx.draw(svg, limits: limits)
        limits.maxOutputPixels -= 1
        #expect(throws: SVG.LimitError(resource: .outputPixels, limit: 511)) {
            try ctx.draw(svg, limits: limits)
        }
    }

    @Test
    func surfaceCapacityIsReusedAfterAPop() throws {
        let ctx = try Self.bitmap()
        let group = #"<g opacity="0.5">\#(rect)</g>"#
        let adjacent = try image(group + group)
        let nested = try image(#"<g opacity="0.5">\#(group)</g>"#)
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 16 * 16
        try ctx.draw(adjacent, limits: limits)
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 256)) {
            try ctx.draw(nested, limits: limits)
        }
        try ctx.draw(adjacent, limits: limits)
    }

    @Test
    func aMidDrawFailurePreservesCallerStateAndPath() throws {
        let ctx = try Self.bitmap()
        ctx.translateBy(x: 2, y: 3)
        ctx.addRect(CGRect(x: 1, y: 1, width: 3, height: 4))
        let start = ctx.ctm
        let clip = ctx.boundingBoxOfClipPath
        let path = ctx.path
        let svg = try image(#"<g transform="translate(1,2)" opacity="0.6">\#(rect)</g>"#)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4
        #expect(throws: SVG.LimitError(resource: .work, limit: 4)) {
            try ctx.draw(svg, limits: limits)
        }
        #expect(ctx.ctm == start)
        #expect(ctx.boundingBoxOfClipPath == clip)
        #expect(ctx.path == path)
        try ctx.draw(svg, limits: .untrusted)
        #expect(ctx.ctm == start)
        #expect(ctx.path == path)
    }

    @Test
    func invalidViewportIsRejectedBeforeTouchingTheContext() throws {
        let svg = try image(rect)
        let ctx = try Self.bitmap()
        #expect(throws: SVG.DrawingError.invalidViewport) {
            try ctx.draw(svg, in: CGRect(x: 0, y: 0, width: CGFloat.nan, height: 1), limits: .untrusted)
        }
        #expect(throws: SVG.DrawingError.invalidViewport) {
            try ctx.draw(svg, in: .zero, limits: .untrusted)
        }
    }

    @Test
    func supportsPDFContexts() throws {
        let output = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: output as CFMutableData))
        var mediaBox = CGRect(x: 0, y: 0, width: 16, height: 16)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &mediaBox, nil))
        let svg = try image(rect)
        context.beginPDFPage(nil)
        try context.draw(svg, limits: .untrusted)
        context.endPDFPage()
        context.closePDF()
        let provider = try #require(CGDataProvider(data: output as CFData))
        let pdf = try #require(CGPDFDocument(provider))
        #expect(pdf.numberOfPages == 1)
    }

    @Test
    func checksCancellationBeforeDrawing() async throws {
        let svg = try image(rect)
        let task = Task {
            let ctx = try Self.bitmap()
            withUnsafeCurrentTask { $0?.cancel() }
            try ctx.draw(svg, limits: .untrusted)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
#endif
