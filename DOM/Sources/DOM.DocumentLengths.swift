// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

package extension DOM {
    /// CSS Values 4 §6.1. Keep these separate from absolute units. A scanner
    /// without the document and the cascade cannot convert them to pixels.
    enum DocumentUnit: String, Sendable {
        case rem, rex, ch, rch, ic, ric
        case vw, vh, vi, vb, vmin, vmax
    }

    /// A style declaration must keep its unit until it is applied to an
    /// element. A single stylesheet rule may match several font sizes.
    struct DocumentLength: Hashable, Sendable {
        package var value: Float
        package let unit: DocumentUnit

        package func resolve(in document: DocumentLengths, fontSize: Float) -> Float? {
            guard let scale = document.scale(for: unit, fontSize: fontSize) else { return nil }
            let length = value * scale
            return length.isFinite ? length : nil
        }
    }

    /// The outer drawing establishes a fixed viewport. Nested viewBoxes change
    /// the percentage basis, but never the size of a viewport unit.
    struct DocumentLengths: Sendable {
        /// SVG 2 §8.9. The normalized diagonal of two finite sides fits in a Float
        /// even when their squares overflow, or are too small to represent.
        package static func normalizedDiagonal(_ width: Float, _ height: Float) -> Float {
            let w = Double(width)
            let h = Double(height)
            return Float(((w * w + h * h) / 2).squareRoot())
        }

        package var rootFontSize: Float
        package private(set) var rootFontSizeOverflow = false
        package var viewport: XMLParser.Viewport?
        package var vertical: Bool

        package init(
            rootFontSize: Float = DOM.FontSize.initial,
            viewport: XMLParser.Viewport? = nil,
            vertical: Bool = false
        ) {
            self.rootFontSize = rootFontSize
            self.viewport = viewport
            self.vertical = vertical
        }

        package init(root: DOM.PresentationAttributes, viewport: XMLParser.Viewport?) {
            self.init(viewport: viewport, vertical: (root.writingMode ?? .horizontal) != .horizontal)
            // rem in the root font-size itself refers to the initial size.
            if let specified = root.fontSize {
                let size = specified.checkedSize(inheriting: DOM.FontSize.initial, document: self)
                self.rootFontSizeOverflow = size == nil
                self.rootFontSize = size ?? DOM.FontSize.initial
            }
        }

        /// The DOM has no font engine. Use the CSS metric fallbacks for the
        /// x-height, the zero advance and the full-width ideograph advance.
        package func scale(for unit: DocumentUnit, fontSize: Float) -> Float? {
            let side: Float?
            switch unit {
            case .rem, .ric: return rootFontSize
            case .rex, .rch: return rootFontSize / 2
            case .ch: return fontSize / 2
            case .ic: return fontSize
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
