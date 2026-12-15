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

    enum Replay: CaseIterable {
        case stroke, fill, clip, outline, dash
    }

    @Test(arguments: Replay.allCases)
    func eachNativeUseOfSharedGeometryCountsTowardsWork(_ operation: Replay) throws {
        let ctx = try Self.bitmap()
        let renderer = CGRenderer(context: ctx)
        let path = CGMutablePath()
        path.move(to: .zero)
        for index in 1...128 {
            path.addLine(to: CGPoint(x: CGFloat(index) / 4, y: index.isMultiple(of: 2) ? 8 : 16))
        }
        let command: RendererCommand<CGTypes>
        switch operation {
        case .stroke: command = .stroke(path)
        case .fill: command = .fill(path, rule: .winding)
        case .clip: command = .setClip(path: path, rule: .winding)
        case .outline: command = .clipStrokeOutline(path)
        case .dash: command = .setLineDash(phase: 0, lengths: Array(repeating: 2, count: 128))
        }
        var limits = SVG.Limits.untrusted
        limits.maxWork = 160
        let initial = ctx.ctm
        let clip = ctx.boundingBoxOfClipPath
        try SVGExecution.run(limits: limits) { renderer.perform([.pushState, command, .popState]) }
        #expect(throws: SVG.LimitError(resource: .work, limit: 160)) {
            try SVGExecution.run(limits: limits) {
                renderer.perform([.pushState, command, .translate(tx: 4, ty: 2), command, .popState])
            }
        }
        #expect(ctx.ctm == initial)
        #expect(ctx.boundingBoxOfClipPath == clip)
    }

    @Test(arguments: [false, true])
    func surfaceWorkAccumulatesAcrossSiblingGroups(usePattern: Bool) throws {
        let body: String
        let definitions: String
        if usePattern {
            definitions = """
                <defs>
                    <pattern id="p" patternUnits="userSpaceOnUse" width="16" height="16">\(rect)</pattern>
                </defs>
                """
            body = #"<rect width="16" height="16" fill="url(#p)"/>"#
        } else {
            definitions = ""
            body = #"<g opacity="0.5">"# + rect + "</g>"
        }
        let one = try image(definitions + body)
        let two = try image(definitions + body + body)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 110
        let ctx = try Self.bitmap()
        try ctx.draw(two, limits: limits)
        ctx.scaleBy(x: 4, y: 4)
        try ctx.draw(one, limits: limits)
        #expect(throws: SVG.LimitError(resource: .work, limit: 110)) {
            try ctx.draw(two, limits: limits)
        }
        try ctx.draw(two, limits: .untrusted)
    }

    enum Paint: CaseIterable {
        case image, linear, radial, fill, stroke, clip, outline
    }

    @Test(arguments: Paint.allCases)
    func repeatedPaintIsLimitedByVisibleDeviceArea(_ paint: Paint) throws {
        typealias Command = RendererCommand<CGTypes>
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        let path = CGPath(ellipseIn: bounds, transform: nil)
        let gradient = CGProvider().createGradient(
            from: LayerTree.Gradient(stops: [
                .init(offset: 0, color: LayerTree.Color(0, 0, 0), opacity: 1),
                .init(offset: 1, color: LayerTree.Color(255, 255, 255), opacity: 1),
            ])
        )
        let operation: Command
        switch paint {
        case .image:
            let source = try Self.bitmap()
            operation = .draw(image: try #require(source.makeImage()), in: bounds)
        case .linear:
            operation = .drawLinearGradient(gradient, from: .zero, to: .init(x: 16, y: 0))
        case .radial:
            operation = .drawRadialGradient(
                gradient,
                startCenter: .zero,
                startRadius: 0,
                endCenter: .zero,
                endRadius: 16
            )
        case .fill: operation = .fill(path, rule: .winding)
        case .stroke: operation = .stroke(path)
        case .clip: operation = .setClip(path: path, rule: .winding)
        case .outline: operation = .clipStrokeOutline(path)
        }
        func draw(_ commands: [Command], scale: CGFloat, clip: CGRect) throws {
            let context = try Self.bitmap()
            context.scaleBy(x: scale, y: scale)
            context.clip(to: clip)
            let initial = context.boundingBoxOfClipPath
            defer { #expect(context.boundingBoxOfClipPath == initial) }
            var limits = SVG.Limits.untrusted
            limits.maxWork = 208
            try SVGExecution.run(limits: limits) { CGRenderer(context: context).perform(commands) }
        }
        let single: [Command] = [.pushState, operation, .popState]
        let repeated = Array(repeating: single, count: 16).flatMap { $0 }
        try draw(single, scale: 4, clip: bounds)
        try draw(repeated, scale: 1, clip: bounds)
        try draw(repeated, scale: 4, clip: CGRect(x: 4, y: 4, width: 4, height: 4))
        #expect(throws: SVG.LimitError(resource: .work, limit: 208)) {
            try draw(repeated, scale: 4, clip: bounds)
        }
    }

    @Test
    func coverageUsesRestoredLineWidthEvenForAHorizontalPath() throws {
        let path = CGMutablePath()
        path.move(to: .init(x: 0, y: 8))
        path.addLine(to: .init(x: 16, y: 8))
        func stroke(_ width: CGFloat) throws {
            let context = try Self.bitmap()
            context.scaleBy(x: 4, y: 4)
            var limits = SVG.Limits.untrusted
            limits.maxWork = 10
            try SVGExecution.run(limits: limits) {
                CGRenderer(context: context).perform([
                    .setLine(width: width), .setLineJoin(.bevel), .pushState, .setLine(width: 0.5), .popState,
                    .stroke(path),
                ])
            }
        }
        try stroke(0.5)
        #expect(throws: SVG.LimitError(resource: .work, limit: 10)) { try stroke(16) }
    }

    @Test
    func paintBoundsExcludeOffscreenPixelsAndDoNotInflateUnderShear() throws {
        let ctx = try Self.bitmap()
        ctx.scaleBy(x: 2, y: 2)
        #expect(ctx.visiblePaintPixels(in: CGRect(x: 2, y: 3, width: 2, height: 3)) == 24)
        #expect(ctx.visiblePaintPixels(in: CGRect(x: 40, y: 40, width: 500, height: 500)) == 0)
        ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 30, d: 1, tx: 0, ty: 0))
        let initial = ctx.ctm
        #expect(ctx.visiblePaintPixels() == 64 * 64)
        #expect(ctx.ctm == initial)
    }

    private func filtered(_ primitives: String, repeatCount: Int = 1) throws -> SVG {
        let defs = """
            <defs>
              <filter id="f" x="0" y="0" width="16" height="16" filterUnits="userSpaceOnUse">
                \(primitives)
              </filter>
            </defs>
            """
        let group = #"<g filter="url(#f)">\#(rect)</g>"#
        return try image(defs + String(repeating: group, count: repeatCount))
    }

    @Test
    func chargesFilterWorkAcrossSiblingsAndReusesScratch() throws {
        let ctx = try Self.bitmap()
        let svg = try filtered(#"<feGaussianBlur stdDeviation="1"/>"#, repeatCount: 2)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 2 * 16 * 16 * 6
        limits.maxSurfacePixels = 2 * 16 * 16
        try ctx.draw(svg, limits: limits)
        limits.maxFilterWork -= 1
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 3071)) {
            try ctx.draw(svg, limits: limits)
        }
        limits.maxFilterWork += 1
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 511)) {
            try ctx.draw(svg, limits: limits)
        }
        try ctx.draw(svg, limits: .untrusted)
    }

    @Test(arguments: [
        #"<feTurbulence numOctaves="2" baseFrequency="0.2"/>"#,
        #"<feConvolveMatrix order="3" kernelMatrix="1 1 1 1 1 1 1 1 1"/>"#,
        #"<feMorphology operator="dilate" radius="2"/>"#,
    ])
    func weightsExpensiveFilterOperations(_ primitive: String) throws {
        let ctx = try Self.bitmap()
        let svg = try filtered(primitive)
        var limits = SVG.Limits.untrusted
        limits.maxFilterWork = 7 * 16 * 16
        #expect(throws: SVG.LimitError(resource: .filterWork, limit: 1792)) {
            try ctx.draw(svg, limits: limits)
        }
        try ctx.draw(svg, limits: .untrusted)
    }

    @Test
    func maskStaysChargedWhileItsClipIsActive() throws {
        let ctx = try Self.bitmap()
        let mask = #"<defs><mask id="m"><rect width="16" height="16" fill="white"/></mask></defs>"#
        let group = #"<g mask="url(#m)"><g opacity="0.5">\#(rect)</g></g>"#
        let svg = try image(mask + group + group)
        var limits = SVG.Limits.untrusted
        // The luminance mask, its transparency group and the nested opacity group overlap.
        limits.maxSurfacePixels = 3 * 16 * 16
        try ctx.draw(svg, limits: limits)
        limits.maxSurfacePixels -= 1
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 767)) {
            try ctx.draw(svg, limits: limits)
        }
    }

    @Test
    func patternChecksBothTileSizeAndRepeatCount() throws {
        let ctx = try Self.bitmap()
        func pattern(side: Double) throws -> SVG {
            try image(
                """
                <defs>
                  <pattern id="p" width="\(side)" height="\(side)" patternUnits="userSpaceOnUse">
                    \(rect)
                  </pattern>
                </defs>
                <rect width="16" height="16" fill="url(#p)"/>
                """
            )
        }
        let large = try pattern(side: 32)
        let repeated = try pattern(side: 0.25)
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 512
        limits.maxWork = 512
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 512)) {
            try ctx.draw(large, limits: limits)
        }
        #expect(throws: SVG.LimitError(resource: .work, limit: 512)) {
            try ctx.draw(repeated, limits: limits)
        }
        try ctx.draw(pattern(side: 4), limits: limits)
    }

    @Test(arguments: [
        #"width="256" height="0.004""#,
        #"width="4" height="4" patternTransform="scale(0.001 64)""#,
    ])
    func countsPartialTilesAlongEachAxis(_ attributes: String) throws {
        let ctx = try Self.bitmap()
        let svg = try image(
            """
            <defs>
              <pattern id="p" \(attributes) patternUnits="userSpaceOnUse">\(rect)</pattern>
            </defs>
            <rect width="16" height="16" fill="url(#p)"/>
            """
        )
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 512
        limits.maxWork = 512
        #expect(throws: SVG.LimitError(resource: .work, limit: 512)) {
            try ctx.draw(svg, limits: limits)
        }
    }

    @Test
    func partialTileCountIncludesBothEdgesAndPatternOrigin() {
        let pattern = CGTransformingPattern(
            bounds: CGRect(x: 1, y: 1, width: 10, height: 10),
            contents: []
        )
        #expect(pattern.repeatCount(in: .zero) == 0)
        #expect(pattern.repeatCount(in: CGRect(x: 1, y: 1, width: 10, height: 10)) == 1)
        #expect(pattern.repeatCount(in: CGRect(x: 0, y: 0, width: 10, height: 10)) == 4)
        #expect(pattern.repeatCount(in: CGRect(x: -1, y: -1, width: 30, height: 20)) == 12)
    }

    private func translucentPattern() throws -> SVG {
        try image(
            """
            <defs>
              <pattern id="tile" patternUnits="userSpaceOnUse" width="4" height="4">
                <g opacity="0.5"><rect width="4" height="4" fill="red"/></g>
              </pattern>
            </defs>
            <rect width="16" height="16" fill="url(#tile)"/>
            """
        )
    }

    @Test
    func concurrentPatternCallbacksKeepTheCorrectBudget() async throws {
        let svg = try translucentPattern()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<4 {
                group.addTask {
                    let ctx = try Self.bitmap()
                    ctx.clear(CGRect(x: 0, y: 0, width: 64, height: 64))
                    if index.isMultiple(of: 2) {
                        // The tile fits exactly. Its nested opacity group requires more space.
                        var limits = SVG.Limits.untrusted
                        limits.maxSurfacePixels = 16
                        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 16)) {
                            try ctx.draw(svg, limits: limits)
                        }
                    } else {
                        try ctx.draw(svg, limits: .untrusted)
                        let data = try #require(ctx.data)
                        let bytes = UnsafeRawBufferPointer(start: data, count: ctx.height * ctx.bytesPerRow)
                        #expect(bytes.contains(where: { $0 != 0 }))
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    @Test
    func patternCallbackFailurePropagatesOutOfPDFExport() throws {
        let svg = try translucentPattern()
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 16
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 16)) {
            _ = try svg.pdfData(limits: limits)
        }
        #expect(try !svg.pdfData(limits: .untrusted).isEmpty)
    }

    // Interrupt both before and after reserving the single fill's work and surface.
    @Test(arguments: [4, 8])
    func aMidDrawFailurePreservesCallerStateAndPath(maxWork: Int) throws {
        let ctx = try Self.bitmap()
        ctx.setAlpha(0.25)
        ctx.translateBy(x: 2, y: 3)
        ctx.addRect(CGRect(x: 1, y: 1, width: 3, height: 4))
        let start = ctx.ctm
        let clip = ctx.boundingBoxOfClipPath
        let path = ctx.path
        let svg = try image(#"<g transform="translate(1,2)" opacity="0.6">\#(rect)</g>"#)
        var limits = SVG.Limits.untrusted
        limits.maxWork = maxWork
        #expect(throws: SVG.LimitError(resource: .work, limit: maxWork)) {
            try ctx.draw(svg, limits: limits)
        }
        #expect(ctx.ctm == start)
        #expect(ctx.boundingBoxOfClipPath == clip)
        #expect(ctx.path == path)
        try ctx.draw(svg, limits: .untrusted)
        #expect(ctx.ctm == start)
        #expect(ctx.path == path)
        // Filling the caller's clip consumes its path. Sample outside the translated SVG
        // after checking both restores to confirm the caller still draws at quarter alpha.
        ctx.fill(clip)
        let bytes = try #require(ctx.data?.assumingMemoryBound(to: UInt8.self))
        #expect(abs(Int(bytes[3]) - 64) <= 1)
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
