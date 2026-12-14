// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreText) && canImport(CoreGraphics)
import CoreGraphics
import CoreText
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct SVGGlyphLimitsTests {
    @Test
    func transformedGlyphContoursMatchCoreGraphicsAppend() {
        let glyph = CGMutablePath()
        glyph.move(to: .zero)
        glyph.addLine(to: CGPoint(x: 4, y: 0))
        glyph.addQuadCurve(to: CGPoint(x: 3, y: 8), control: CGPoint(x: 6, y: 4))
        glyph.addCurve(
            to: CGPoint(x: 0, y: 1),
            control1: CGPoint(x: -4, y: 5),
            control2: CGPoint(x: -2, y: 1)
        )
        glyph.closeSubpath()
        let expected = CGMutablePath()
        let actual = CGMutablePath()
        for index in 0..<64 {
            let transform = CGAffineTransform(a: 0, b: 2, c: 1, d: 0, tx: CGFloat(index) * 16, ty: 10)
            expected.addPath(glyph, transform: transform)
            actual.appendGlyph(glyph, applying: transform)
        }
        #expect(actual == expected)
    }

    @Test
    func chargesEveryCopyOfAnOutline() throws {
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: 2, y: 3))
        var limits = SVG.Limits.untrusted
        limits.maxWork = 32
        #expect(throws: SVG.LimitError(resource: .work, limit: 32)) {
            try SVGExecution.run(limits: limits) {
                var budget = GlyphOutlineBudget()
                let first = budget.charge(path, glyph: 1, bold: false)
                let second = budget.charge(path, glyph: 1, bold: false)
                let third = budget.charge(path, glyph: 1, bold: false)
                #expect(first && second && !third)
            }
        }
        limits.maxWork = 31
        #expect(throws: SVG.LimitError(resource: .work, limit: 31)) {
            try SVGExecution.run(limits: limits) {
                var budget = GlyphOutlineBudget()
                let accepted = budget.charge(path, glyph: 1, bold: true)
                #expect(!accepted)
            }
        }
    }

    @Test
    func streamedOutlinesKeepCoreTextPlacementOnBothAxes() throws {
        let font = CGProvider.createCTFont(for: [.postScript("Times-Roman")], size: 64)
        let text = "x\u{0301}"
        let line = text.toLine(font: font)
        let origin = CGPoint(x: 14, y: 87)
        let expected = CGMutablePath()
        let runs = CTLineGetGlyphRuns(line)
        for index in 0..<CFArrayGetCount(runs) {
            let run = unsafeBitCast(CFArrayGetValueAtIndex(runs, index), to: CTRun.self)
            let face = text.resolveRunFont(attributes: CTRunGetAttributes(run) as NSDictionary, fallback: font)
            for glyphIndex in 0..<CTRunGetGlyphCount(run) {
                let range = CFRange(location: glyphIndex, length: 1)
                var glyph = CGGlyph(0)
                var position = CGPoint.zero
                CTRunGetGlyphs(run, range, &glyph)
                CTRunGetPositions(run, range, &position)
                let outline = try #require(CTFontCreatePathForGlyph(face, glyph, nil))
                let transform = CGAffineTransform(
                    a: 1,
                    b: 0,
                    c: 0,
                    d: -1,
                    tx: origin.x + position.x,
                    ty: origin.y - position.y
                )
                expected.addPath(outline, transform: transform)
            }
        }
        let actual = try #require(text.toPath(font: font, origin: origin))
        #expect(actual == expected)
    }

    @Test
    func synthesizedBoldFollowsRotatedAndStretchedGlyphs() throws {
        let font = CGProvider.createCTFont(for: [.postScript("Helvetica")], size: 18)
        var letter = UniChar(65)
        var glyph: CGGlyph = 0
        let found = CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1)
        try #require(found)
        var writer = GlyphOutlineWriter(face: font, synthesis: [.bold, .oblique])
        #expect(writer.boldOffset > 0)
        let local = CGMutablePath()
        let drawn = writer.append(glyph, to: local)
        try #require(drawn && !local.isEmpty)
        let transform = CGAffineTransform(a: 0, b: 2, c: -1, d: 0, tx: 76, ty: 30)
        let expected = CGMutablePath()
        expected.addPath(local, transform: transform)
        let actual = CGMutablePath()
        let transformed = writer.append(glyph, transform: transform, to: actual)
        #expect(transformed)
        let a = actual.boundingBoxOfPath
        let b = expected.boundingBoxOfPath
        #expect(abs(a.minX - b.minX) < 0.001)
        #expect(abs(a.minY - b.minY) < 0.001)
        #expect(abs(a.maxX - b.maxX) < 0.001)
        #expect(abs(a.maxY - b.maxY) < 0.001)
    }

    @Test
    func bothShapedAndPositionedTextCheckTheOutlineCost() throws {
        let font = CGProvider.createCTFont(for: [.postScript("Helvetica")], size: 18)
        let face = CTFontCopyPostScriptName(font) as String
        var letter = UniChar(65)
        var glyph: CGGlyph = 0
        let found = CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1)
        try #require(found)
        let run = LayerTree.GlyphRun(
            attributes: .init(color: .black, font: [.postScript(face)], size: 18, anchor: .start, baseline: .auto),
            fontName: face,
            glyphs: [glyph],
            positions: [.init(0, 18)]
        )
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1
        #expect(throws: SVG.LimitError(resource: .work, limit: 1)) {
            try SVGExecution.run(limits: limits) {
                #expect("A".toGlyphs(font: font).isEmpty)
            }
        }
        #expect(throws: SVG.LimitError(resource: .work, limit: 1)) {
            try SVGExecution.run(limits: limits) {
                #expect(CGProvider.createGlyphPath(from: run) == nil)
            }
        }
        try SVGExecution.run(limits: .untrusted) {
            #expect("A".toGlyphs(font: font).count == 1)
            #expect(CGProvider.createGlyphPath(from: run)?.isEmpty == false)
        }
    }
}
#endif
