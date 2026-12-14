// SwiftDraw • Color glyph support. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import Foundation
import ImageIO
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct ColorGlyphTests {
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
        var images = [CGGlyph: LayerTree.Image]()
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
        return try builder.makeColorGlyphLayer(for: run, face: font)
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
