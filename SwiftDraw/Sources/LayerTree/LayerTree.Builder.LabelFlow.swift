// SwiftDraw • Native labels in foreignObject. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import SwiftDrawDOM

extension LayerTree.Builder.LabelLayout {
    /// Separate blocks from inline content before typesetting. In particular, Mermaid wraps
    /// block paragraphs in styled inline spans. Their style passes through to the paragraph.
    struct Flow {
        enum Item {
            case inline(Paragraph)
            case block(DOM.Label, Style)
        }

        var items = [Item]()
        private var paragraph = Paragraph()

        mutating func collect(_ children: [DOM.Label.Node], style: Style) throws {
            for child in children {
                try SVGResourceBudget.check()
                switch child {
                case .text(let text):
                    if style.size > 0 { try paragraph.append(text, style: style) }
                case .lineBreak:
                    paragraph.lineBreak(style: style)
                case .element(let element):
                    if element.display == .inline {
                        let inherited = try style.inheriting(element)
                        let controls = Self.directionalControls(element, direction: inherited.direction)
                        if let controls { paragraph.control(controls.open, style: style, opening: true) }
                        try collect(element.children, style: inherited)
                        if let controls { paragraph.control(controls.close, style: style, opening: false) }
                    } else {
                        flush()
                        items.append(.block(element, style))
                    }
                }
            }
        }

        /// CSS Writing Modes §2.2 expresses inline embeddings and isolates as Unicode controls.
        /// Let the same Core Text paragraph shape both sides of an inline direction change.
        private static func directionalControls(
            _ element: DOM.Label,
            direction: DOM.Label.Direction
        ) -> (open: String, close: String)? {
            guard element.unicodeBidi != .normal else { return nil }
            for child in element.children {
                if case .element(let inner) = child, inner.display != .inline { return nil }
            }
            let rtl = direction == .rtl
            switch element.unicodeBidi {
            case .normal: return nil
            case .embed: return (rtl ? "\u{202B}" : "\u{202A}", "\u{202C}")
            case .override: return (rtl ? "\u{202E}" : "\u{202D}", "\u{202C}")
            case .isolateOverride: return (rtl ? "\u{2068}\u{202E}" : "\u{2068}\u{202D}", "\u{202C}\u{2069}")
            case .isolate:
                if direction == .auto { return ("\u{2068}", "\u{2069}") }
                return (rtl ? "\u{2067}" : "\u{2066}", "\u{2069}")
            case .plaintext: return ("\u{2068}", "\u{2069}")
            }
        }

        mutating func flush() {
            if !paragraph.runs.isEmpty { items.append(.inline(paragraph)) }
            paragraph = Paragraph()
        }
    }

    /// Collapse only CSS document whitespace. NBSP, ideographic space, emoji sequences and bidi
    /// controls survive unchanged. A collapsed space can span element boundaries.
    struct Paragraph {
        struct Run {
            var text: String
            var style: Style
        }
        var runs = [Run]()
        private var pendingSpace = false
        private var atLineStart = true

        mutating func control(_ value: String, style: Style, opening: Bool) {
            if opening, pendingSpace {
                runs.append(.init(text: " ", style: style))
                pendingSpace = false
            }
            var marker = style
            marker.visible = false
            marker.spacing = 0
            runs.append(.init(text: value, style: marker))
        }

        mutating func lineBreak(style: Style) {
            pendingSpace = false
            atLineStart = true
            runs.append(.init(text: "\n", style: style))
        }

        mutating func append(_ text: String, style: Style) throws {
            guard SVGResourceBudget.spend(text.utf8.count) else {
                try SVGResourceBudget.check()
                return
            }
            let preserve = [.pre, .preWrap, .breakSpaces].contains(style.whiteSpace)
            var buffer = ""
            for scalar in text.unicodeScalars {
                if (scalar.value == 10 || scalar.value == 13) && (preserve || style.whiteSpace == .preLine) {
                    pendingSpace = false
                    atLineStart = true
                    buffer.append("\n")
                    continue
                }
                switch scalar.value {
                case 9, 10, 12, 13, 32:
                    if preserve {
                        if pendingSpace { buffer.append(" ") }
                        pendingSpace = false
                        buffer.unicodeScalars.append(scalar)
                        atLineStart = false
                    } else {
                        pendingSpace = !atLineStart
                    }
                default:
                    if pendingSpace { buffer.append(" ") }
                    pendingSpace = false
                    atLineStart = false
                    buffer.unicodeScalars.append(scalar)
                }
            }
            if !buffer.isEmpty { runs.append(.init(text: buffer, style: style)) }
        }
    }
}
#endif
