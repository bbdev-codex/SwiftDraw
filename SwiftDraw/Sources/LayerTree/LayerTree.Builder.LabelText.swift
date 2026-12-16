// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import Foundation
import SwiftDrawDOM

extension LayerTree.Builder.LabelLayout {
    typealias LabelIssue = LayerTree.Builder.LabelIssue

    typealias FontKey = LayerTree.Builder.DocumentFonts.Key

    final class Font {
        let attributes: LayerTree.TextAttributes
        let face: CTFont
        let ascent: Float
        let descent: Float
        let normalHeight: Float
        let subsets: CGProvider.FontSubsets?

        init(attributes: LayerTree.TextAttributes) {
            self.attributes = attributes
            let selected = CGProvider.createFont(for: attributes)
            let primary = selected.primaryIndex.map { attributes.font[$0] }
            self.face = selected.font
            self.subsets = selected.subsets
            self.ascent = LayerTree.Builder.browserAscent(of: face, primary: primary)
            self.descent = Float(CTFontGetDescent(face))
            self.normalHeight = LayerTree.Builder.normalLineHeight(ascent: self.ascent, face: face)
        }
    }

    private func font(for style: Style) throws -> Font {
        guard style.family.count <= 64, LayerTree.Builder.admitFamilies(style.family) else {
            throw LabelIssue("label exceeds the font limit")
        }
        let key = FontKey(style.metrics)
        if let cached = fonts[key] { return cached }
        guard fonts.count < 256 else { throw LabelIssue("label exceeds the font limit") }
        let families = builder.fontCascade(style.family, weight: style.weight, style: style.slant, usage: fontUsage)
        let attributes = LayerTree.TextAttributes(
            color: .black,
            font: families,
            size: max(style.size, 0.01),
            weight: style.weight,
            isItalic: style.slant != .normal,
            anchor: .start,
            baseline: .auto
        )
        let font = Font(attributes: attributes)
        fonts[key] = font
        return font
    }

    struct RunStyle {
        let style: Style
        let font: Font
        let spacer: Float?
        let box: Box?
    }

    struct TextBox {
        let style: Style
        let width: Float
        let lines: [Line]
    }

    struct Line {
        struct Run {
            let shaped: CTRun
            let face: CTFont
            let format: RunStyle
        }

        var runs = [Run]()
        var width: Float = 0
        var above: Float = 0
        var below: Float = 0
        var rtl = false
        private var hasMetrics = false

        /// Each inline box contributes half its extra leading above and half below. The parent's
        /// font contributes a zero-width strut even for an empty line created by a break.
        mutating func include(_ style: Style, font: Font) throws {
            guard style.size > 0 else { return }
            let specifiedHeight: Float
            switch style.metrics.height {
            case .normal:
                specifiedHeight = font.normalHeight
            case .multiplier(let scale):
                specifiedHeight = style.size * scale
            case .points(let length):
                specifiedHeight = length
            }
            guard specifiedHeight.isFinite, specifiedHeight <= 1_048_576 else {
                throw LabelIssue("invalid label line height")
            }
            // Resolve CSS layout units before accumulating rows so fractional heights such as
            // 1.6 × 16px do not drift across pixel boundaries in a multiline label.
            let height = (specifiedHeight * 64).rounded(.down) / 64
            let baseline = (height + font.ascent - font.descent) / 2 + style.rise
            include(height: height, baseline: baseline)
        }

        mutating func include(height: Float, baseline: Float) {
            above = hasMetrics ? max(above, baseline) : baseline
            below = hasMetrics ? max(below, height - baseline) : height - baseline
            hasMetrics = true
        }
    }

    private static let styleKey = NSAttributedString.Key("SwiftDrawLabelStyle")

    /// One unfinished paragraph. Its format index is also the next
    /// unprocessed run, so neither text nor font charges are replayed
    /// when an inline block returns to its parent.
    final class Composition {
        fileprivate let paragraph: Paragraph
        fileprivate let text = NSMutableAttributedString(string: "")
        fileprivate var formats = [RunStyle]()
        fileprivate var attachmentFont: Font?
        private let paragraphStyle: CTParagraphStyle

        init(_ paragraph: Paragraph, style: Style) {
            self.paragraph = paragraph
            self.paragraphStyle = LayerTree.Builder.LabelLayout.paragraphStyle(direction: style.direction)
        }

        func attach(_ box: Box) throws {
            guard let face = attachmentFont, formats.count < paragraph.runs.count else {
                throw LabelIssue("unexpected inline box")
            }
            let run = paragraph.runs[formats.count]
            var embedded = box
            if run.box?.vertical == .middle {
                embedded.baseline = (embedded.height + Float(CTFontGetXHeight(face.face))) / 2
            }
            try append(run, face: face, box: embedded)
            attachmentFont = nil
        }

        // A base letter and its mark can belong to separate inline elements.
        // Select a face for each cluster across adjacent spans of the same font,
        // while preserving the original style keys, colors and languages.
        private var pending: (font: Font, value: NSMutableAttributedString)?

        fileprivate func flush() {
            guard let group = pending else { return }
            text.append(group.font.subsets?.select(in: group.value) ?? group.value)
            pending = nil
        }

        fileprivate func append(_ run: Paragraph.Run, face: Font, box: Box?) throws {
            var attributes: [NSAttributedString.Key: Any] = [
                .init(kCTFontAttributeName as String): face.face,
                .init(kCTParagraphStyleAttributeName as String): paragraphStyle,
                LayerTree.Builder.LabelLayout.styleKey: NSNumber(value: formats.count),
            ]
            if let language = run.style.language {
                attributes[.init(kCTLanguageAttributeName as String)] = language
            }
            if let space = box?.width ?? run.spacer {
                attributes[.init(kCTRunDelegateAttributeName as String)] = try LayerTree.Builder.LabelLayout.spacer(
                    width: max(0, space)
                )
            } else if run.style.spacing != 0 {
                attributes[.init(kCTKernAttributeName as String)] = NSNumber(value: run.style.spacing)
            }
            formats.append(RunStyle(style: run.style, font: face, spacer: run.spacer, box: box))
            let span = NSAttributedString(string: run.text, attributes: attributes)
            if box == nil, run.spacer == nil, face.subsets != nil {
                if let group = pending, group.font === face {
                    group.value.append(span)
                } else {
                    flush()
                    pending = (face, NSMutableAttributedString(attributedString: span))
                }
            } else {
                flush()
                text.append(span)
            }
        }
    }

    func nextAttachment(in composition: Composition) throws -> (DOM.Label, Style)? {
        while composition.formats.count < composition.paragraph.runs.count {
            let run = composition.paragraph.runs[composition.formats.count]
            let face = try font(for: run.style)
            if let element = run.box {
                composition.attachmentFont = face
                return (element, run.style)
            }
            try composition.append(run, face: face, box: nil)
        }
        composition.flush()
        return nil
    }

    func typeset(_ composition: Composition, style: Style, width: Float, fit: Bool) throws -> Box {
        let text = composition.text
        let formats = composition.formats
        // The options variant can decline pathological Unicode input. Keep bounded layout
        // enabled and let the enclosing switch select its SVG branch when shaping is refused.
        guard
            let typesetter = CTTypesetterCreateWithAttributedStringAndOptions(
                CGProvider.FontSubsets.preservingLetters(in: text),
                nil
            )
        else {
            throw LabelIssue("Core Text declined to shape this label")
        }
        let lines = try wrap(typesetter, text: text, style: style, formats: formats, width: width)
        let measuredWidth = fit ? (lines.map(\.width).max() ?? 0) : width
        let layer = try newLayer()
        textBoxes[ObjectIdentifier(layer)] = TextBox(style: style, width: measuredWidth, lines: lines)
        let height = lines.reduce(Float.zero) { $0 + $1.above + $1.below }
        return Box(layer: layer, width: measuredWidth, height: height, baseline: lines.last.map { height - $0.below })
    }

    /// Inline padding and margins consume horizontal space during line breaking without painting
    /// text or increasing the line height. The delegate owns its width until Core Text releases it.
    private static func spacer(width: Float) throws -> CTRunDelegate {
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateCurrentVersion,
            dealloc: { Unmanaged<NSNumber>.fromOpaque($0).release() },
            getAscent: { _ in 0 },
            getDescent: { _ in 0 },
            getWidth: { CGFloat(Unmanaged<NSNumber>.fromOpaque($0).takeUnretainedValue().doubleValue) }
        )
        let value = Unmanaged.passRetained(NSNumber(value: width))
        guard let delegate = CTRunDelegateCreate(&callbacks, value.toOpaque()) else {
            value.release()
            throw LabelIssue("could not allocate inline label spacing")
        }
        return delegate
    }

    private enum PaintStep {
        case layer(LayerTree.Layer, offset: Float)
        case lines(LineCursor)
    }

    private struct LineCursor {
        let text: TextBox
        let layer: LayerTree.Layer
        let top: Float
        var y: Float
        var line = 0
        var run = 0
    }

    /// Snap the line baseline in the local CSS viewport, after fractional flex positioning and
    /// before SVG transforms. Never round individual glyphs, advances, or diacritics.
    func drawText(in layer: LayerTree.Layer, offset: Float) throws {
        var pending = [PaintStep.layer(layer, offset: offset)]
        while let step = pending.popLast() {
            try SVGResourceBudget.check()
            switch step {
            case let .layer(node, parent):
                let top = parent + node.transform.toMatrix().ty
                if let text = textBoxes.removeValue(forKey: ObjectIdentifier(node)) {
                    pending.append(.lines(.init(text: text, layer: node, top: top, y: top)))
                } else {
                    for case .layer(let child) in node.contents.reversed() {
                        pending.append(.layer(child, offset: top))
                    }
                }
            case .lines(var cursor):
                if let embedded = try drawLines(&cursor) {
                    pending.append(.lines(cursor))
                    pending.append(.layer(embedded, offset: cursor.top))
                }
            }
        }
    }

    /// Pause at each attachment so glyph and image budgets follow paint
    /// order even if a child contains attachments of its own.
    private func drawLines(_ cursor: inout LineCursor) throws -> LayerTree.Layer? {
        let text = cursor.text
        let top = cursor.top
        while cursor.line < text.lines.count {
            let line = text.lines[cursor.line]
            let x = text.style.horizontalOffset(text.width - line.width, rtl: line.rtl)
            while cursor.run < line.runs.count {
                let run = line.runs[cursor.run]
                cursor.run += 1
                let baseline = cursor.y + line.above - run.format.style.rise
                if let box = run.format.box {
                    var origin = CGPoint.zero
                    guard CTRunGetGlyphCount(run.shaped) > 0 else { continue }
                    CTRunGetPositions(run.shaped, CFRange(location: 0, length: 1), &origin)
                    let dy = baseline - top - (box.baseline ?? box.height)
                    let embedded = box.placed(x: x + Float(origin.x), y: dy)
                    cursor.layer.appendContents(.layer(embedded))
                    return embedded
                }
                try draw(run, at: .init(x, baseline.rounded() - top), into: cursor.layer)
            }
            cursor.y += line.above + line.below
            cursor.run = 0
            cursor.line += 1
        }
        return nil
    }

    private static func paragraphStyle(direction: DOM.Label.Direction) -> CTParagraphStyle {
        let writing: CTWritingDirection
        switch direction {
        case .rtl: writing = .rightToLeft
        case .ltr: writing = .leftToRight
        case .auto: writing = .natural
        }
        return LayerTree.Builder.textParagraphStyle(writing)
    }

    /// Indices throughout are UTF-16 offsets supplied by Core Text. Hard breaks are excluded from
    /// shaped lines so they never contribute a glyph or affect bidi ordering.
    private func wrap(
        _ typesetter: CTTypesetter,
        text: NSAttributedString,
        style: Style,
        formats: [RunStyle],
        width: Float
    ) throws -> [Line] {
        let string = text.string as NSString
        let strut = try font(for: style)
        var lines = [Line]()
        var start = 0
        while start < string.length {
            let range = NSRange(location: start, length: string.length - start)
            let hard = string.range(of: "\n", range: range).location
            let end = hard == NSNotFound ? string.length : hard
            repeat {
                guard remainingLines > 0 else { throw LabelIssue("label exceeds the line limit") }
                remainingLines -= 1
                try SVGResourceBudget.check()
                let index = (text.attribute(Self.styleKey, at: start, effectiveRange: nil) as? NSNumber)?.intValue ?? 0
                let current = formats[index].style
                var stop = end
                if start < end, current.whiteSpace != .nowrap, current.whiteSpace != .pre {
                    let count = CTTypesetterSuggestLineBreak(typesetter, start, Double(max(width, 0.01)))
                    stop = min(end, start + count)
                    if stop <= start { stop = min(end, NSMaxRange(string.rangeOfComposedCharacterSequence(at: start))) }
                    if !current.breakWords { stop = Self.wordBoundary(after: stop, in: string, end: end) }
                }
                var visibleEnd = stop
                if [.normal, .nowrap, .preLine].contains(current.whiteSpace) {
                    while visibleEnd > start, string.character(at: visibleEnd - 1) == 32 { visibleEnd -= 1 }
                }
                var line = Line()
                line.rtl = style.direction == .rtl
                try line.include(style, font: strut)
                if visibleEnd > start {
                    let range = CFRange(location: start, length: visibleEnd - start)
                    let shaped = CTTypesetterCreateLine(typesetter, range)
                    line.width = Float(CTLineGetTypographicBounds(shaped, nil, nil, nil))
                    guard line.width.isFinite else { throw LabelIssue("invalid label text width") }
                    let runs = CTLineGetGlyphRuns(shaped)
                    for i in 0..<CFArrayGetCount(runs) {
                        let run = unsafeBitCast(CFArrayGetValueAtIndex(runs, i), to: CTRun.self)
                        let attributes = CTRunGetAttributes(run) as NSDictionary
                        guard let index = (attributes[Self.styleKey.rawValue] as? NSNumber)?.intValue,
                            formats.indices.contains(index)
                        else { throw LabelIssue("missing label style") }
                        let format = formats[index]
                        let face = "".resolveRunFont(attributes: attributes, fallback: format.font.face)
                        if style.direction == .auto, CTRunGetStringRange(run).location == start {
                            line.rtl = CTRunGetStatus(run).contains(.rightToLeft)
                        }
                        if let box = format.box {
                            line.include(height: box.height, baseline: (box.baseline ?? box.height) + format.style.rise)
                        } else {
                            try line.include(format.style, font: format.font)
                        }
                        line.runs.append(.init(shaped: run, face: face, format: format))
                    }
                }
                lines.append(line)
                start = stop
            } while start < end
            start = end + 1
        }
        return lines
    }

    /// Core Text allows an emergency break inside an overlong word. CSS normal wrapping lets it
    /// overflow instead. Keep ordinary Latin words together without changing CJK break opportunities.
    private static func wordBoundary(after proposed: Int, in string: NSString, end: Int) -> Int {
        func isWord(_ unit: unichar) -> Bool {
            (48...57).contains(unit) || (65...90).contains(unit) || (97...122).contains(unit) || unit == 95
        }
        guard proposed > 0, proposed < end, isWord(string.character(at: proposed - 1)) else { return proposed }
        var index = proposed
        while index < end, isWord(string.character(at: index)) { index += 1 }
        while index < end, string.character(at: index) == 32 { index += 1 }
        return index
    }

    private func draw(_ run: Line.Run, at baseline: LayerTree.Point, into layer: LayerTree.Layer) throws {
        let style = run.format.style
        let count = CTRunGetGlyphCount(run.shaped)
        guard count > 0, style.visible, style.opacity > 0, style.size > 0 else { return }
        guard count <= remainingGlyphs, SVGResourceBudget.spend(count) else {
            throw LabelIssue("label exceeds the glyph limit")
        }
        remainingGlyphs -= count
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run.shaped, .init(), &glyphs)
        CTRunGetPositions(run.shaped, .init(), &positions)
        let y = baseline.y
        let x = baseline.x + Float(positions[0].x)
        let width = run.format.spacer ?? Float(CTRunGetTypographicBounds(run.shaped, .init(), nil, nil, nil))
        if let background = style.background {
            let ascent = run.format.font.ascent + style.backgroundTop
            let height = ascent + run.format.font.descent + style.backgroundBottom
            let rect = LayerTree.Rect(x: x, y: y - ascent, width: width, height: height)
            layer.appendContents(rectangle(rect, color: background, style: style))
        }
        guard run.format.spacer == nil else { return }
        var attributes = run.format.font.attributes
        attributes.color = LayerTree.Color.create(from: style.color, current: .keyword(.black)).withAlpha(style.opacity)
        let glyphRun = LayerTree.GlyphRun(
            attributes: attributes,
            fontName: CTFontCopyPostScriptName(run.face) as String,
            fontSlot: run.format.font.subsets?.index(in: CTRunGetAttributes(run.shaped) as NSDictionary, for: run.face),
            glyphs: glyphs,
            positions: positions.map { .init(baseline.x + Float($0.x), y - Float($0.y)) }
        )
        if let colors = try builder.makeColorGlyphLayer(for: glyphRun, face: run.face, images: &colorGlyphs) {
            layer.appendContents(.layer(colors))
        } else {
            layer.appendContents(.glyphs(glyphRun))
        }
        let thickness = max(0.5, Float(CTFontGetUnderlineThickness(run.face)))
        if style.underline {
            let rect = LayerTree.Rect(
                x: x,
                y: y - Float(CTFontGetUnderlinePosition(run.face)),
                width: width,
                height: thickness
            )
            layer.appendContents(rectangle(rect, color: style.color, style: style))
        }
        if style.strike {
            let rect = LayerTree.Rect(
                x: x,
                y: y - Float(CTFontGetXHeight(run.face)) / 2,
                width: width,
                height: thickness
            )
            layer.appendContents(rectangle(rect, color: style.color, style: style))
        }
    }
}
#endif
