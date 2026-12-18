// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct SVGCheckedDrawingTests {
    private let rect = #"<rect width="16" height="16" fill="red"/>"#

    private func image(_ body: String, side: Int = 16) throws -> SVG {
        try #require(SVG(xml: #"<svg width="\#(side)" height="\#(side)">\#(body)</svg>"#))
    }

    private static func bitmap(side: Int = 64) throws -> CGContext {
        try #require(
            CGContext(
                data: nil,
                width: side,
                height: side,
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

        /// More work than one use takes, and less than two. The edges of the zigzag overlap.
        var limit: Int {
            switch self {
            case .stroke, .outline: 4_500
            case .fill, .clip: 340
            case .dash: 160
            }
        }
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
        limits.maxWork = operation.limit
        let initial = ctx.ctm
        let clip = ctx.boundingBoxOfClipPath
        try SVGExecution.run(limits: limits) { renderer.perform([.pushState, command, .popState]) }
        #expect(throws: SVG.LimitError(resource: .work, limit: operation.limit)) {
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

    /// Core Graphics repeats the contents of a tile for each one that shows, also when it reads a page.
    enum Tiles: CaseIterable {
        case many, nested

        var definitions: String {
            func pattern(_ id: String, side: Int, _ contents: String) -> String {
                #"<pattern id="\#(id)" width="\#(side)" height="\#(side)" patternUnits="userSpaceOnUse">\#(contents)</pattern>"#
            }
            switch self {
            case .many:
                // 40,000 tiles with 1,000 lines each
                return pattern("p", side: 1, String(repeating: #"<path d="M0 0h1" stroke="red"/>"#, count: 1000))
            case .nested:
                // four fills in each tile of five levels
                let levels = (1...5).map { level in
                    let fill = #"<rect width="5" height="5" fill="url(#p\#(level - 1))"/>"#
                    return pattern(level == 5 ? "p" : "p\(level)", side: 5, String(repeating: fill, count: 4))
                }
                return pattern("p0", side: 2, #"<rect width="1" height="1"/>"#) + levels.joined()
            }
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: Tiles.allCases)
    func fillsAreChargedForWhatTheirTilesRepeat(_ tiles: Tiles) throws {
        let svg = try image(tiles.definitions + #"<rect width="200" height="200" fill="url(#p)"/>"#, side: 200)
        let ctx = try Self.bitmap(side: 200)
        #expect(throws: SVG.LimitError(resource: .work, limit: 8_000_000)) { try ctx.draw(svg, limits: .untrusted) }
        #expect(throws: SVG.LimitError(resource: .work, limit: 8_000_000)) { try svg.pdfData(limits: .untrusted) }
    }

    @Test
    func fillsAreChargedForTheTilesTheyShow() throws {
        let hatch = """
            <pattern id="p" width="2" height="2" patternUnits="userSpaceOnUse">
              <path d="M0 2 2 0" stroke="red"/>
            </pattern>
            """
        let bars = (0..<200).map { #"<rect x="\#($0 * 4)" width="2" height="\#($0 % 90)" fill="url(#p)"/>"# }
        let svg = try image(hatch + bars.joined(), side: 800)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 400_000
        #expect(throws: Never.self) { try svg.pdfData(limits: limits) }
    }

    /// Core Graphics mixes a translucent pixel several times as slowly as it replaces one.
    @Test(arguments: [#"fill-opacity=".5""#, #"fill="none" stroke="red" stroke-width="400" stroke-opacity=".5""#])
    func translucentPaintIsChargedForMixing(_ paint: String) throws {
        func draw(_ paint: String) throws {
            let shapes = String(repeating: #"<path d="M0 100h200v100h-200z" \#(paint)/>"#, count: 100)
            var limits = SVG.Limits.untrusted
            limits.maxWork = 12_000
            try Self.bitmap(side: 200).draw(try image(shapes, side: 200), limits: limits)
        }
        try draw(paint.replacingOccurrences(of: #"-opacity=".5""#, with: #"-opacity="1""#))
        #expect(throws: SVG.LimitError(resource: .work, limit: 12_000)) { try draw(paint) }
    }

    @Test
    func groupsAreChargedForWhatTheyPaint() throws {
        let dots = (0..<1_000).map { index in
            #"<circle cx="\#(index % 40 * 20)" cy="\#(index / 40 * 20)" r="4" stroke="white" opacity="0.6"/>"#
        }
        let svg = try image(dots.joined(), side: 800)
        #expect(throws: Never.self) { try svg.pdfData(limits: .untrusted) }
        #expect(throws: Never.self) { try Self.bitmap(side: 800).draw(svg, limits: .untrusted) }
    }

    /// A layer over all of this bitmap takes a tenth of a second.
    @Test(.timeLimit(.minutes(1)), arguments: ["matrix(1 1 1 1 0 0)", "translate(-5000)"])
    func groupsThatPaintNothingTakeNoLayer(_ transform: String) throws {
        let group = #"<g opacity="0.5">\#(rect)<circle r="9"/></g>"#
        let groups = String(repeating: group, count: 1_000)
        let svg = try image(#"<g transform="\#(transform)">\#(groups)</g>"#, side: 3_000)
        try Self.bitmap(side: 3_000).draw(svg, limits: .untrusted)
    }

    /// Drawing without limits gives each group a layer over the whole clip.
    @Test(arguments: [
        #"<g opacity=".5" transform="rotate(30)"><path d="M20 9 40 9 22 14" stroke="red" stroke-width="3"/></g>"#,
        #"<g opacity=".5"><path d="M9 9 30 30" stroke="red" stroke-width="9" stroke-linecap="square"/><path d="M0 9h9v9z"/></g>"#,
        #"<g opacity=".5" transform="scale(-1 2)"><g opacity=".5" transform="translate(-30 9)"><circle r="7.3"/><path d="M0 0h9v9z"/></g></g>"#,
        #"<linearGradient id="g"><stop/><stop offset="1" stop-color="red"/></linearGradient><g opacity=".5"><circle cx="30" cy="30" r="9" fill="url(#g)" stroke="url(#g)" stroke-width="7"/></g>"#,
        #"<mask id="m"><circle cx="30" cy="30" r="20" fill="white"/></mask><g opacity=".5" mask="url(#m)"><path d="M9 9h30v30z"/><path d="M0 9h30v30z"/></g>"#,
        #"<filter id="f"><feGaussianBlur stdDeviation="3"/></filter><g opacity=".5"><circle cx="30" cy="30" r="9" filter="url(#f)"/><path d="M0 9h9v9z"/></g>"#,
        #"<circle cx="30" cy="30" r="20" fill="red"/><g style="mix-blend-mode:difference"><circle cx="20" cy="30" r="15" fill="lime"/><circle cx="40" cy="30" r="15" fill="aqua"/></g>"#,
        #"<g opacity=".5"><text x="5" y="40" font-size="30" stroke="red">ag</text></g>"#,
        #"<pattern id="p" width="5" height="7" patternUnits="userSpaceOnUse"><path d="M0 0h3v4z"/></pattern><g opacity=".5"><path d="M20 21h23v19z" fill="url(#p)"/><g opacity=".5"><circle cx="20" cy="45" r="11" fill="url(#p)" stroke="red"/></g></g>"#,
        #"<g opacity=".5"><path d="M-20 -20h200v200h-200z"/><path d="M0 0 1e30 1e30" stroke="red"/></g>"#,
    ])
    func layersAreLargeEnoughForTheirContents(_ body: String) throws {
        func pixels(_ draw: (CGContext) throws -> Void) throws -> [UInt8] {
            let ctx = try Self.bitmap()
            try draw(ctx)
            return Array(UnsafeRawBufferPointer(start: ctx.data, count: ctx.bytesPerRow * ctx.height))
        }
        let svg = try image(#"<g transform="rotate(6)">\#(body)</g>"#, side: 64)
        let unchecked = try pixels { $0.draw(svg) }
        #expect(unchecked.contains { $0 > 0 })
        #expect(try pixels { try $0.draw(svg, limits: .untrusted) } == unchecked)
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
