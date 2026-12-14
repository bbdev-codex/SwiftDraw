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

        mutating func collect(
            _ children: [DOM.Label.Node],
            style: Style,
            width: Float,
            flex: Bool = false,
            nested: Bool = false
        ) throws {
            // An inline-block amidst prose is one unbreakable attachment on the line. Keep
            // standalone generator containers and flex items on the simpler block path.
            let embed = !flex && (nested || Self.hasInlineSiblings(children))
            for child in children {
                try SVGResourceBudget.check()
                switch child {
                case .text(let text):
                    if style.size > 0 { try paragraph.append(text, style: style) }
                case .lineBreak:
                    paragraph.lineBreak(style: style)
                case .element(let element):
                    if element.display == .inline {
                        try inline(element, style: style, width: width)
                    } else if embed && (element.display == .inlineBlock || element.display == .inlineFlex) {
                        paragraph.box(element, style: style)
                    } else {
                        flush()
                        items.append(.block(element, style))
                    }
                }
            }
        }

        private static func hasInlineSiblings(_ children: [DOM.Label.Node]) -> Bool {
            guard children.count > 1 else { return false }
            var count = 0
            for child in children {
                switch child {
                case .text(let text):
                    if text.utf8.contains(where: { $0 > 32 }) { count += 1 }
                case .lineBreak:
                    count += 1
                case .element(let element):
                    if [.inline, .inlineBlock, .inlineFlex].contains(element.display) { count += 1 }
                }
                if count > 1 { return true }
            }
            return false
        }

        private mutating func inline(_ element: DOM.Label, style: Style, width: Float) throws {
            var inherited = try style.inheriting(element)
            let controls = Self.directionalControls(element, direction: inherited.direction)
            let padding = try Insets(element.padding, style: inherited, width: width)
            let margin = try Insets(element.margin, style: inherited, width: width)
            if element.background != nil {
                inherited.backgroundTop = padding.top
                inherited.backgroundBottom = padding.bottom
            }
            let rtl = inherited.direction == .rtl
            if controls != nil || padding.width > 0 || margin.width > 0 {
                paragraph.flushSpace()
            }
            if let controls { paragraph.control(controls.open, style: style) }
            paragraph.space(rtl ? margin.right : margin.left, style: style)
            paragraph.space(rtl ? padding.right : padding.left, style: inherited)
            try collect(element.children, style: inherited, width: width, nested: true)
            paragraph.space(rtl ? padding.left : padding.right, style: inherited)
            paragraph.space(rtl ? margin.left : margin.right, style: style)
            if let controls { paragraph.control(controls.close, style: style) }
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
            var spacer: Float?
            var box: DOM.Label?
        }
        var runs = [Run]()
        private var pendingSpace: Style?
        private var atLineStart = true

        mutating func flushSpace() {
            if let style = pendingSpace {
                runs.append(.init(text: " ", style: style))
                pendingSpace = nil
            }
        }

        private mutating func flushSpace(into buffer: inout String) {
            guard pendingSpace != nil else { return }
            // A space carried across markup belongs to the font and color where it originated.
            // Otherwise a smaller following subscript changes the spacing of the parent text.
            if buffer.isEmpty {
                flushSpace()
            } else {
                buffer.append(" ")
                pendingSpace = nil
            }
        }

        mutating func space(_ width: Float, style: Style) {
            guard width > 0 else { return }
            runs.append(.init(text: "\u{FFFC}", style: style, spacer: width))
            atLineStart = false
        }

        mutating func box(_ element: DOM.Label, style: Style) {
            flushSpace()
            runs.append(.init(text: "\u{FFFC}", style: style, box: element))
            atLineStart = false
        }

        mutating func control(_ value: String, style: Style) {
            var marker = style
            marker.visible = false
            marker.spacing = 0
            runs.append(.init(text: value, style: marker))
        }

        mutating func lineBreak(style: Style) {
            pendingSpace = nil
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
                    pendingSpace = nil
                    atLineStart = true
                    buffer.append("\n")
                    continue
                }
                switch scalar.value {
                case 9, 10, 12, 13, 32:
                    if preserve {
                        flushSpace(into: &buffer)
                        buffer.unicodeScalars.append(scalar)
                        atLineStart = false
                    } else if !atLineStart && pendingSpace == nil {
                        pendingSpace = style
                    }
                default:
                    flushSpace(into: &buffer)
                    atLineStart = false
                    buffer.unicodeScalars.append(scalar)
                }
            }
            if !buffer.isEmpty { runs.append(.init(text: buffer, style: style)) }
        }
    }
}
#endif
