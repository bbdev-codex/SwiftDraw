//
//  CGPath+Segment.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 10/3/17.
//  Copyright 2020 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

#if canImport(CoreGraphics)
import CoreText
import Foundation
import SwiftDrawDOM
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension CGPath {
    func doApply(action: @escaping (CGPathElement) -> ()) {
        var action = action
        withUnsafeMutablePointer(to: &action) { action in
            apply(info: action) {
                let action = $0!.bindMemory(to: ((CGPathElement) -> ()).self, capacity: 1).pointee
                action($1.pointee)
            }
        }
    }
}

extension CGPath {
    enum Segment: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case quad(CGPoint, CGPoint)
        case cubic(CGPoint, CGPoint, CGPoint)
        case close
    }

    func segments() -> [Segment] {
        var segments = [Segment]()
        doApply {
            let p = $0
            switch (p.type) {
            case .moveToPoint:
                segments.append(Segment.move(p.points[0]))
            case .addLineToPoint:
                segments.append(Segment.line(p.points[0]))
            case .addQuadCurveToPoint:
                segments.append(Segment.quad(p.points[0], p.points[1]))
            case .addCurveToPoint:
                segments.append(Segment.cubic(p.points[0], p.points[1], p.points[2]))
            case .closeSubpath:
                segments.append(Segment.close)
            @unknown default:
                ()
            }
        }
        return segments
    }
}

extension CGPath {

    /// The path as LayerTree segments. A quadratic curve (TrueType glyph outlines) becomes the cubic
    /// that traces it exactly, with control points two thirds of the way from each end to its control.
    func makePath() -> LayerTree.Path {
        var segments = [LayerTree.Path.Segment]()
        var current = CGPoint.zero
        var start = CGPoint.zero
        for segment in self.segments() {
            switch segment {
            case .move(let point):
                segments.append(.move(to: .init(point)))
                current = point
                start = point
            case .line(let point):
                segments.append(.line(to: .init(point)))
                current = point
            case .cubic(let control1, let control2, let point):
                segments.append(.cubic(to: .init(point), control1: .init(control1), control2: .init(control2)))
                current = point
            case .quad(let control, let point):
                let (control1, control2) = Self.makeCubicControls(from: current, quadControl: control, to: point)
                segments.append(.cubic(to: .init(point), control1: .init(control1), control2: .init(control2)))
                current = point
            case .close:
                segments.append(.close)
                current = start
            }
        }
        return LayerTree.Path(segments)
    }

    /// The control points of the cubic Bézier equal to the quadratic from `start` through `control` to `end`
    static func makeCubicControls(
        from start: CGPoint,
        quadControl control: CGPoint,
        to end: CGPoint
    ) -> (CGPoint, CGPoint) {
        (
            CGPoint(x: start.x + 2 / 3 * (control.x - start.x), y: start.y + 2 / 3 * (control.y - start.y)),
            CGPoint(x: end.x + 2 / 3 * (control.x - end.x), y: end.y + 2 / 3 * (control.y - end.y))
        )
    }
}

private extension LayerTree.Point {
    init(_ p: CGPoint) {
        self.init(
            LayerTree.Float(p.x),
            LayerTree.Float((p.y))
        )
    }
}

extension String {

    /// - Parameter ligatures: false keeps only the ligatures the script requires (CSS: letter-spacing
    ///   turns optional ligatures off)
    func toLine(
        font: CTFont,
        kerning: Bool = true,
        ligatures: Bool = true,
        rightToLeft: Bool = false,
        bidi: DOM.UnicodeBidi = .normal,
        verticalForms: Bool = false,
        language: String? = nil,
        subsets: CGProvider.FontSubsets? = nil
    ) -> CTLine {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        if let language { attributes[kCTLanguageAttributeName] = language }
        if verticalForms { attributes[kCTVerticalFormsAttributeName] = true }
        // The initial SVG direction is LTR even if the first strong character is
        // Arabic or Hebrew. Only plaintext asks Core Text to infer a paragraph.
        if bidi != .plaintext {
            let direction = rightToLeft ? CTWritingDirection.rightToLeft : .leftToRight
            if bidi == .override || bidi == .isolateOverride {
                attributes[kCTWritingDirectionAttributeName] = [
                    Int(direction.rawValue) | Int(kCTWritingDirectionOverride)
                ]
            }
            attributes[kCTParagraphStyleAttributeName] = LayerTree.Builder.textParagraphStyle(direction)
        }
        if !kerning {
            // a kern of zero turns the font's own kerning off
            attributes[kCTKernAttributeName] = 0
        }
        if !ligatures {
            attributes[kCTLigatureAttributeName] = 0
        }
        let attString = CFAttributedStringCreate(nil, self as CFString, attributes as CFDictionary)!
        if subsets != nil || unicodeScalars.contains("\u{200D}") {
            let span = attString as NSAttributedString
            let selected = subsets?.select(in: span) ?? span
            return CTLineCreateWithAttributedString(CGProvider.FontSubsets.preservingLetters(in: selected))
        }
        return CTLineCreateWithAttributedString(attString)
    }

    /// The glyph outlines of the text, with the bold and oblique each run's font needs synthesized
    func toPath(
        font: CTFont,
        origin: CGPoint = .zero,
        rightToLeft: Bool = false,
        bidi: DOM.UnicodeBidi = .normal,
        language: String? = nil,
        subsets: CGProvider.FontSubsets? = nil,
        synthesis: (CTFont) -> LayerTree.FontSynthesis = { _ in [] }
    ) -> CGPath? {
        let path = CGMutablePath()
        // SwiftDraw fork change. Emit directly into the destination to avoid retaining
        // one CGPath per glyph and a translated copy of the entire line.
        let completed = visitGlyphs(
            font: font,
            kerning: true,
            rightToLeft: rightToLeft,
            bidi: bidi,
            language: language,
            subsets: subsets,
            synthesis: synthesis
        ) {
            writer,
            glyph,
            position,
            _ in
            let transform = CGAffineTransform(
                translationX: origin.x + position.x,
                y: origin.y + position.y
            )
            return writer.append(glyph, transform: transform, to: path)
        }
        return completed ? path : nil
    }

    /// One glyph of a line of text: its outline about its own origin on the baseline (y down),
    /// where that origin sits along the line, and how far it advances the line.
    struct Glyph {
        var path: CGPath
        var x: CGFloat
        var y: CGFloat
        var advance: CGFloat
    }

    /// The glyphs of the text in line order, with the bold and oblique each run's font needs synthesized
    func toGlyphs(
        font: CTFont,
        kerning: Bool = true,
        rightToLeft: Bool = false,
        synthesis: (CTFont) -> LayerTree.FontSynthesis = { _ in [] }
    ) -> [Glyph] {
        var glyphs = [Glyph]()
        let completed = visitGlyphs(font: font, kerning: kerning, rightToLeft: rightToLeft, synthesis: synthesis) {
            writer,
            glyph,
            position,
            advance in
            let outline = CGMutablePath()
            guard writer.append(glyph, to: outline) else { return false }
            glyphs.append(Glyph(path: outline, x: position.x, y: position.y, advance: advance))
            return true
        }
        return completed ? glyphs : []
    }

    /// Core Text positions include both axes. In particular, the vertical placement of
    /// Arabic vowel signs and combining accents can differ from the run's baseline.
    private func visitGlyphs(
        font: CTFont,
        kerning: Bool,
        rightToLeft: Bool,
        bidi: DOM.UnicodeBidi = .normal,
        language: String? = nil,
        subsets: CGProvider.FontSubsets? = nil,
        synthesis: (CTFont) -> LayerTree.FontSynthesis,
        emit: (inout GlyphOutlineWriter, CGGlyph, CGPoint, CGFloat) -> Bool
    ) -> Bool {
        let line = toLine(
            font: font,
            kerning: kerning,
            rightToLeft: rightToLeft,
            bidi: bidi,
            language: language,
            subsets: subsets
        )
        let glyphRuns = CTLineGetGlyphRuns(line)
        // synthesized bold widens each glyph's advance, moving the glyphs after it
        var boldAdvance = CGFloat(0)

        for idx in 0..<CFArrayGetCount(glyphRuns) {
            let val = CFArrayGetValueAtIndex(glyphRuns, idx)
            let run = unsafeBitCast(val, to: CTRun.self)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = resolveRunFont(attributes: attributes, fallback: font)
            // SwiftDraw fork change. Account for the generated outlines before adding them to the line.
            let style = subsets?.synthesis(in: attributes, for: runFont) ?? synthesis(runFont)
            var writer = GlyphOutlineWriter(face: runFont, synthesis: style)
            let boldOffset = writer.boldOffset
            for idx in 0..<CTRunGetGlyphCount(run) {
                guard !Task.isCancelled else { return false }
                let glyphRange = CFRange(location: idx, length: 1)
                var glyph: CGGlyph = 0
                var position: CGPoint = .zero
                var advance: CGSize = .zero
                CTRunGetGlyphs(run, glyphRange, &glyph)
                CTRunGetPositions(run, glyphRange, &position)
                CTRunGetAdvances(run, glyphRange, &advance)
                let point = CGPoint(x: position.x + boldAdvance, y: -position.y)
                guard emit(&writer, glyph, point, advance.width + boldOffset) else { return false }
                boldAdvance += boldOffset
            }
        }

        return true
    }

    /// The width of the text, including the advance synthesized bold adds to each glyph
    func toWidth(
        font: CTFont,
        rightToLeft: Bool = false,
        bidi: DOM.UnicodeBidi = .normal,
        language: String? = nil,
        subsets: CGProvider.FontSubsets? = nil,
        synthesis: (CTFont) -> LayerTree.FontSynthesis = { _ in [] }
    ) -> CGFloat {
        let line = toLine(font: font, rightToLeft: rightToLeft, bidi: bidi, language: language, subsets: subsets)
        var width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let glyphRuns = CTLineGetGlyphRuns(line)
        for idx in 0..<CFArrayGetCount(glyphRuns) {
            let run = unsafeBitCast(CFArrayGetValueAtIndex(glyphRuns, idx), to: CTRun.self)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = resolveRunFont(attributes: attributes, fallback: font)
            let style = subsets?.synthesis(in: attributes, for: runFont) ?? synthesis(runFont)
            if style.contains(.bold) {
                width += Self.syntheticBoldOffset(for: runFont) * CGFloat(CTRunGetGlyphCount(run))
            }
        }
        return width
    }

    /// WebKit's synthesized bold: each glyph drawn again this far to the right
    static func syntheticBoldOffset(for font: CTFont) -> CGFloat {
        CTFontGetSize(font) * CGFloat(LayerTree.FontSynthesis.boldOffsetRatio)
    }

    /// WebKit's synthesized oblique: glyphs skewed about the baseline (in glyph space, y up)
    static var syntheticObliqueTransform: CGAffineTransform {
        let angle = CGFloat(LayerTree.FontSynthesis.obliqueAngle) * .pi / 180
        return CGAffineTransform(a: 1, b: 0, c: tan(angle), d: 1, tx: 0, ty: 0)
    }

    // Use the font CoreText resolved for this run, else fall back to the requested font.
    func resolveRunFont(attributes: NSDictionary, fallback: CTFont) -> CTFont {
        guard let value = attributes[kCTFontAttributeName] else {
            return fallback
        }
        // CoreFoundation type bridging: ensure it's a CTFont before use.
        if CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() {
            return unsafeDowncast(value as AnyObject, to: CTFont.self)
        }
        return fallback
    }
}

#endif
