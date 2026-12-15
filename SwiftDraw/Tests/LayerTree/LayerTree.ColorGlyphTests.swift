// SwiftDraw fork • Color glyph support. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import Foundation
import ImageIO
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct ColorGlyphTests {
    private func images(in layer: LayerTree.Layer) -> [LayerTree.Image] {
        layer.contents.flatMap { item -> [LayerTree.Image] in
            switch item {
            case .layer(let child): return images(in: child)
            case .image(let image): return [image]
            default: return []
            }
        }
    }

    enum Placement: CaseIterable { case rotated, vertical, path, styled, html }

    @Test(arguments: Placement.allCases)
    func repeatedGlyphsAcrossStyledOrRotatedRunsFitOneSmallSurfaceBudget(_ placement: Placement) throws {
        let faces = String(repeating: "😀", count: 32)
        let label: String
        switch placement {
        case .rotated:
            label = "<text x='20' y='50' rotate='15'>\(faces)</text>"
        case .vertical:
            label = "<text x='50' y='20' rotate='15' writing-mode='vertical-rl'>\(faces)</text>"
        case .path:
            label = "<text rotate='15'><textPath path='M10 50H1000'>\(faces)</textPath></text>"
        case .styled:
            label = "<text x='20' y='50'>\(String(repeating: "<tspan>😀</tspan>", count: 32))</text>"
        case .html:
            label = """
                <foreignObject width="1000" height="80">
                  <div xmlns="http://www.w3.org/1999/xhtml">\(String(repeating: "<span>😀</span>", count: 32))</div>
                </foreignObject>
                """
        }
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="1024" height="1024" font-size="18" font-family="Helvetica">
                  \(label)
                </svg>
                """
        )
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 32768
        let layer = try SVGExecution.run(limits: limits) {
            LayerTree.Builder(svg: svg).makeLayer()
        }
        let copies = images(in: layer)
        try #require(copies.count == 32)
        #expect(copies.allSatisfy { $0.bitmap == copies[0].bitmap })
    }

    @Test
    func revisitingAnEmojiFaceDoesNotAllocateAnotherRasterSurface() throws {
        let repeated = String(repeating: "😀本", count: 32)
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="64" height="2048">
                  <text x="32" y="16" writing-mode="vertical-rl" font-size="18">\(repeated)</text>
                </svg>
                """
        )
        let builder = LayerTree.Builder(svg: svg)
        let text = try #require(svg.childElements.first as? DOM.Text)
        let state = builder.createState(for: text, inheriting: .init())
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 32768
        let content = try SVGExecution.run(limits: limits) {
            builder.makeTextContents(from: text, with: state)
        }
        guard case .layer(let layer) = content else {
            Issue.record("Missing vertical column")
            return
        }
        let images = layer.contents.compactMap { item -> LayerTree.Image? in
            guard case .layer(let child) = item, case .image(let image) = child.contents.first else { return nil }
            return image
        }
        try #require(images.count == 32)
        #expect(images.allSatisfy { $0.bitmap == images[0].bitmap })
    }

    @Test
    func projectedCopiesReuseTheSourceBitmapAndKeepTheirPositions() throws {
        let builder = LayerTree.Builder(svg: DOM.SVG(width: 120, height: 100))
        let name = "AppleColorEmoji"
        let font = CGProvider.createCTFont(for: [.postScript(name)], size: 18)
        let line = "😀".toLine(font: font)
        let runs = try #require(CTLineGetGlyphRuns(line) as? [CTRun])
        let shaped = try #require(runs.first)
        var glyph = CGGlyph(0)
        CTRunGetGlyphs(shaped, .init(location: 0, length: 1), &glyph)
        var run = LayerTree.GlyphRun(
            attributes: .init(color: .black, font: [.postScript(name)], size: 18, anchor: .start, baseline: .auto),
            fontName: name,
            glyphs: [glyph],
            positions: [.init(10, 22)]
        )
        var images = LayerTree.Builder.ColorGlyphCache()
        let first = try #require(try builder.makeColorGlyphLayer(for: run, face: font, images: &images))
        #expect(images.count == 1)
        run.positions = [.init(10, 50)]
        var limits = SVG.Limits.untrusted
        limits.maxSurfacePixels = 0
        let second = try SVGExecution.run(limits: limits) {
            try builder.makeColorGlyphLayer(for: run, face: font, images: &images)
        }
        guard case .image(let a) = first.contents.first, case .image(let b) = second?.contents.first else {
            Issue.record("Missing projected color glyph")
            return
        }
        #expect(a.bitmap == b.bitmap)
        #expect((b.origin.y - a.origin.y).isApproximately(28, tolerance: 0.001))

        run.scaleX = 2
        run.attributes.color = .gray(white: 0, a: 0.5)
        let stretched = try SVGExecution.run(limits: limits) {
            try builder.makeColorGlyphLayer(for: run, face: font, images: &images)
        }
        guard case .image(let c) = stretched?.contents.first else {
            Issue.record("Missing stretched color glyph")
            return
        }
        #expect(c.bitmap == a.bitmap)
        #expect(stretched?.opacity == 0.5)
        let width = try #require(a.width)
        let stretchedWidth = try #require(c.width)
        #expect(stretchedWidth.isApproximately(2 * width, tolerance: 0.001))
        #expect(c.origin.x.isApproximately(10 + 2 * (a.origin.x - 10), tolerance: 0.001))

        // A new point size requires its own surface even with the same glyph ID.
        let larger = CGProvider.createCTFont(for: [.postScript(name)], size: 36)
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 0)) {
            try SVGExecution.run(limits: limits) {
                try builder.makeColorGlyphLayer(for: run, face: larger, images: &images)
            }
        }
        #expect(images.count == 1)
    }

    @Test(arguments: [Float.infinity, -Float.infinity, Float.nan])
    func rejectsNonfiniteOrigins(_ x: Float) {
        #expect(throws: LayerTree.Error.self) { try draw("😀", face: "AppleColorEmoji", x: x) }
    }

    @Test
    func rejectsOverflowWhenStretchingAColorGlyph() {
        #expect(throws: LayerTree.Error.self) {
            try draw("😀", face: "AppleColorEmoji", scaleX: .greatestFiniteMagnitude)
        }
    }

    private func draw(_ string: String, face: String, x: Float = 4, scaleX: Float = 1) throws -> LayerTree.Layer? {
        let builder = LayerTree.Builder(svg: DOM.SVG(width: 100, height: 50))
        let font = CGProvider.createCTFont(for: [.postScript(face)], size: 18)
        let text = NSAttributedString(string: string, attributes: [.init(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text)
        let runs = try #require(CTLineGetGlyphRuns(line) as? [CTRun])
        let shaped = try #require(runs.first)
        var glyphs = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(shaped))
        try #require(!glyphs.isEmpty)
        CTRunGetGlyphs(shaped, .init(), &glyphs)
        let attributes = LayerTree.TextAttributes(
            color: .black,
            font: [.name(face)],
            size: 18,
            anchor: .start,
            baseline: .auto
        )
        let run = LayerTree.GlyphRun(
            attributes: attributes,
            fontName: face,
            glyphs: [glyphs[0], glyphs[0]],
            positions: [.init(x, 24), .init(30, 24)],
            scaleX: scaleX
        )
        var images = LayerTree.Builder.ColorGlyphCache()
        return try builder.makeColorGlyphLayer(for: run, face: font, images: &images)
    }

    @Test(arguments: ["", "letter-spacing='2'", "textLength='166' lengthAdjust='spacingAndGlyphs'", "stroke='black'"])
    func colorFallbackAndOrdinaryTextShareTheBaseline(_ placement: String) throws {
        let svg = try #require(
            SVG(
                xml: """
                    <svg width="220" height="60">
                        <text x="6" y="42" font-size="32" font-family="Helvetica" \(placement)>🌍 Earth</text>
                    </svg>
                    """
            )
        )
        let context = try #require(
            CGContext(
                data: nil,
                width: 220,
                height: 60,
                bitsPerComponent: 8,
                bytesPerRow: 880,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.translateBy(x: 0, y: 60)
        context.scaleBy(x: 1, y: -1)
        context.draw(svg)
        let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        var color = 0
        var text = 0
        for y in 9...47 {
            for x in 0..<220 {
                let pixel = 4 * (y * 220 + x)
                guard pixels[pixel + 3] > 140 else { continue }
                if x < 50, abs(Int(pixels[pixel]) - Int(pixels[pixel + 2])) > 30 { color += 1 }
                if x > 65, pixels[pixel] < 20, pixels[pixel + 2] < 20 { text += 1 }
            }
        }
        #expect(color > 150)
        #expect(text > 100)
    }

    @Test
    func ordinaryGlyphsKeepTheirVectorOutlines() throws {
        #expect(try draw("A", face: "Helvetica") == nil)
    }

    @Test
    func colorGlyphHasVisibleInkAndCorrectPlacement() throws {
        let layer = try #require(try draw("😀", face: "AppleColorEmoji"))
        try #require(layer.contents.count == 2)
        guard case .image(let first) = layer.contents[0],
            case .image(let second) = layer.contents[1], case .png(let data) = first.bitmap
        else {
            Issue.record("Expected two bitmap glyphs")
            return
        }
        #expect(first.bitmap == second.bitmap)
        #expect((second.origin.x - first.origin.x).isApproximately(26, tolerance: 0.001))
        #expect(first.origin.y < 24)
        #expect(first.origin.y + (first.height ?? 0) > 24)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let context = try #require(
            CGContext(
                data: nil,
                width: 32,
                height: 32,
                bitsPerComponent: 8,
                bytesPerRow: 128,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        let opaque = (0..<1024).filter { pixels[$0 * 4 + 3] > 200 }
        let colorful = opaque.filter { pixels[$0 * 4] > pixels[$0 * 4 + 2] }
        #expect(opaque.count > 200)
        #expect(colorful.count > 150)
    }

    // The same Apple Color Emoji bitmap can have different baseline offsets on macOS and iOS.
    // Compare with a line drawn by Core Text on this system, without consulting the SVG glyph bounds.
    @Test(arguments: ["🌐", "🌍", "🧭", "⛵"])
    func fallbackGlyphFollowsTheLocalCoreTextBaseline(_ character: String) throws {
        let size = character == "🌐" ? 24 : 30
        let font = CTFontCreateWithName("Helvetica" as CFString, CGFloat(size), nil)
        let text = NSAttributedString(string: character, attributes: [.init(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text)
        let reference = try measureGlyph { context in
            context.textPosition = CGPoint(x: 12, y: 20)
            CTLineDraw(line, context)
        }

        let xml = """
            <svg width="64" height="64">
              <text x="12" y="44" font-family="Helvetica" font-size="\(size)">\(character)</text>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        let rendered = try measureGlyph { context in
            context.translateBy(x: 0, y: 64)
            context.scaleBy(x: 1, y: -1)
            context.draw(svg)
        }
        // At 4× allow one pixel of rounding at fractional origins. Check coverage separately so
        // losing pixels on both sides of a glyph cannot pass by preserving its centre.
        #expect(rendered.x.isApproximately(reference.x, tolerance: 1))
        #expect(rendered.y.isApproximately(reference.y, tolerance: 1))
        #expect((rendered.alpha / reference.alpha).isApproximately(1, tolerance: 0.02))
    }

    private func measureGlyph(_ draw: (CGContext) -> Void) throws -> (x: Double, y: Double, alpha: Double) {
        let side = 64 * 4
        let context = try #require(
            CGContext(
                data: nil,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: 4 * side,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.scaleBy(x: 4, y: 4)
        draw(context)
        let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        var alpha = 0.0
        var xMoment = 0.0
        var yMoment = 0.0
        var chromatic = 0
        for y in 0..<side {
            for x in 0..<side {
                let index = 4 * (y * side + x)
                let opacity = Double(pixels[index + 3])
                guard opacity > 0 else { continue }
                alpha += opacity
                xMoment += Double(x) * opacity
                yMoment += Double(y) * opacity
                if abs(Int(pixels[index]) - Int(pixels[index + 2])) > 30 { chromatic += 1 }
            }
        }
        try #require(chromatic > 100)
        try #require(alpha > 0)
        return (xMoment / alpha, yMoment / alpha, alpha)
    }

    @Test
    func chargesResourceBudgetBeforeRasterization() {
        var limits = SVG.Limits()
        limits.maxSurfacePixels = 16
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 16)) {
            try SVGExecution.run(limits: limits) { try draw("😀", face: "AppleColorEmoji") }
        }
    }
}
#endif
