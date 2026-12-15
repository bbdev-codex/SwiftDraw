// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

/// Supplied by the drawing backend when a native font engine is available.
/// A single document owns its private faces, from the first intrinsic-size
/// calculation through generation of its drawing commands.
package protocol SVGFontMeasurements: AnyObject, Sendable {
    func normalLineHeight(for metrics: DOM.FontMetrics) -> DOM.Float?
}

package extension DOM {
    /// CSS Values 4 §6.1. Keep these separate from absolute units. A scanner
    /// without the document and the cascade cannot convert them to pixels.
    enum DocumentUnit: String, Sendable {
        case rem, rex, ch, rch, ic, ric, lh, rlh
        case vw, vh, vi, vb, vmin, vmax
    }

    /// A style declaration must keep its unit until it is applied to an
    /// element. A single stylesheet rule may match several font sizes.
    struct DocumentLength: Hashable, Sendable {
        package var value: Float
        package let unit: DocumentUnit

        package func resolve(in document: DocumentLengths, font: FontMetrics) -> Float? {
            if value == 0, unit == .lh || unit == .rlh { return 0 }
            guard let scale = document.scale(for: unit, font: font) else { return nil }
            let length = value * scale
            return length.isFinite ? length : nil
        }
    }

    /// Computed font properties inherited together by geometry and text. Numbers
    /// follow a new font size while computed lengths stay in user units.
    struct FontMetrics: Sendable {
        package enum Height: Sendable {
            case normal, multiplier(Float), points(Float)
        }

        package var family: [DOM.FontFamily] = [.keyword(.serif)]
        package var weight = 400
        package var style = DOM.FontStyle.normal
        package var writingMode = DOM.WritingMode.horizontal
        package var orientation = DOM.TextOrientation.mixed
        package var size: Float
        package private(set) var sizeOverflow = false
        package private(set) var height = Height.normal

        package init(size: Float = DOM.FontSize.initial) {
            self.size = size
        }

        /// The DOM also runs without an Apple text engine. Keep the portable
        /// estimate when no native measurements were supplied for this document.
        fileprivate func lineSize(using fonts: (any SVGFontMeasurements)?) -> Float {
            switch height {
            case .normal:
                guard size > 0 else { return 0 }
                return fonts?.normalLineHeight(for: self) ?? size * 1.2
            case .multiplier(let scale): return size * scale
            case .points(let length): return length
            }
        }

        /// CSS Values 4 §6.1. The fallback zero has a full em of advance only
        /// when the text is both vertical and upright.
        fileprivate var zeroAdvance: Float {
            writingMode != .horizontal && orientation == .upright ? size : size / 2
        }

        package func applying(
            _ attributes: DOM.PresentationAttributes,
            in document: DocumentLengths,
            isRoot: Bool = false
        ) -> Self {
            applying(
                size: attributes.fontSize,
                lineHeight: attributes.lineHeight,
                family: attributes.fontFamily,
                weight: attributes.fontWeight,
                style: attributes.fontStyle,
                writingMode: attributes.writingMode,
                orientation: attributes.textOrientation,
                in: document,
                isRoot: isRoot
            )
        }

        package func applying(
            size specified: DOM.FontSize?,
            lineHeight: DOM.Label.LineHeight?,
            family: [DOM.FontFamily]? = nil,
            weight: DOM.FontWeight? = nil,
            style: DOM.FontStyle? = nil,
            writingMode: DOM.WritingMode? = nil,
            orientation: DOM.TextOrientation? = nil,
            in document: DocumentLengths,
            isRoot: Bool = false
        ) -> Self {
            var result = self
            if let family { result.family = family }
            if let weight { result.weight = weight.resolved(inheriting: self.weight) }
            if let style { result.style = style }
            if let writingMode { result.writingMode = writingMode }
            if let orientation { result.orientation = orientation }
            if let specified {
                let computed = specified.checkedSize(inheriting: self, document: document)
                result.sizeOverflow = computed == nil
                result.size = computed ?? size
            }
            if let lineHeight {
                // rem in the root's line-height uses its new font size. Both lh
                // and rlh there still use the initial line height.
                var basis = document
                if isRoot, case .length(.document(let length)) = lineHeight, length.unit != .rlh {
                    basis.root = result
                }
                result.height = result.computedHeight(lineHeight, parent: self, document: basis)
            }
            return result
        }

        /// In line-height itself, lh refers to the parent, even though em and
        /// percentages already use this element's new computed font size.
        private func computedHeight(
            _ specified: DOM.Label.LineHeight,
            parent: Self,
            document: DocumentLengths
        ) -> Height {
            switch specified {
            case .inherit: return parent.height
            case .normal: return .normal
            case .multiplier(let factor): return .multiplier(factor)
            case .length(.absolute(let length)): return .points(length)
            case .length(.percentage(let percent)): return .points(percent / 100 * size)
            case .length(.em(let multiple)): return .points(multiple * size)
            case .length(.document(let length)):
                let basis = length.unit == .lh ? parent : self
                return .points(length.resolve(in: document, font: basis) ?? .infinity)
            }
        }
    }

    /// The outer drawing establishes a fixed viewport. Nested viewBoxes change
    /// the percentage basis, but never the size of a viewport unit.
    struct DocumentLengths: Sendable {
        // The task only indicates which engine to use. Neither font data nor
        // the result of a lookup can leak across SVG document boundaries.
        @TaskLocal package static var makeFonts: (@Sendable ([DOM.StyleSheet]) -> any SVGFontMeasurements)?
        package private(set) var fonts: (any SVGFontMeasurements)?

        /// SVG 2 §8.9. The normalized diagonal of two finite sides fits in a Float
        /// even when their squares overflow, or are too small to represent.
        package static func normalizedDiagonal(_ width: Float, _ height: Float) -> Float {
            let w = Double(width)
            let h = Double(height)
            return Float(((w * w + h * h) / 2).squareRoot())
        }

        package fileprivate(set) var root = FontMetrics()
        package var viewport: XMLParser.Viewport?
        package var vertical: Bool

        package init(viewport: XMLParser.Viewport? = nil, vertical: Bool = false) {
            self.viewport = viewport
            self.vertical = vertical
        }

        package init(
            root: DOM.PresentationAttributes,
            viewport: XMLParser.Viewport?,
            fonts: (any SVGFontMeasurements)? = nil
        ) {
            self.init(viewport: viewport, vertical: (root.writingMode ?? .horizontal) != .horizontal)
            self.fonts = fonts
            self.root = self.root.applying(root, in: self, isRoot: true)
        }

        /// The DOM has no font engine. Use the CSS metric fallbacks for the
        /// x-height, the zero advance and the full-width ideograph advance.
        package func scale(for unit: DocumentUnit, font: FontMetrics) -> Float? {
            let side: Float?
            switch unit {
            case .rem, .ric: return root.size
            case .rex: return root.size / 2
            case .rch: return root.zeroAdvance
            case .ch: return font.zeroAdvance
            case .ic: return font.size
            case .lh: return font.lineSize(using: fonts)
            case .rlh: return root.lineSize(using: fonts)
            case .vw: side = viewport?.width
            case .vh: side = viewport?.height
            case .vi: side = vertical ? viewport?.height : viewport?.width
            case .vb: side = vertical ? viewport?.width : viewport?.height
            case .vmin: side = viewport.map { min($0.width, $0.height) }
            case .vmax: side = viewport.map { max($0.width, $0.height) }
            }
            return side.map { $0 / 100 }
        }
    }
}

extension XMLParser.Scanner {
    /// Consume at most the longest possible suffix. No whitespace is permitted
    /// between a number and its unit. Only ASCII letters can name a CSS unit.
    mutating func scanDocumentUnit() -> DOM.DocumentUnit? {
        let bytes = scanner.string.utf8[currentIndex...]
        let suffix = bytes.prefix(5).prefix { (97...122).contains($0 | 32) }
        guard !suffix.isEmpty else { return nil }
        var name = String(decoding: suffix, as: UTF8.self).lowercased()
        // An image has no expanding or collapsing browser controls. Large,
        // small and dynamic viewport lengths therefore share one basis.
        if name.hasPrefix("lv") || name.hasPrefix("sv") || name.hasPrefix("dv") {
            name.removeFirst()
        }
        guard let unit = DOM.DocumentUnit(rawValue: name) else { return nil }
        currentIndex = suffix.endIndex
        scanner.currentIndex = currentIndex
        return unit
    }
}
