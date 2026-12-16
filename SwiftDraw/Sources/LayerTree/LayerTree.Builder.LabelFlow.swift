// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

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

        // SwiftDraw fork change. A span can contain block breaks or further
        // spans. Keep just its remaining siblings and closing runs on the heap.
        private struct InlineFrame {
            var remaining: ArraySlice<DOM.Label.Node>
            let style: Style
            let embed: Bool
            var trailingPadding: Float = 0
            var trailingMargin: Float = 0
            var close: String?
        }

        mutating func collect(
            _ children: [DOM.Label.Node],
            style: Style,
            width: Float,
            flex: Bool = false
        ) throws {
            // An inline-block amidst prose is one unbreakable attachment on the line. Keep
            // standalone generator containers and flex items on the simpler block path.
            let embed = !flex && Self.hasInlineSiblings(children)
            var frame = InlineFrame(remaining: children[...], style: style, embed: embed)
            var parents = [InlineFrame]()
            while true {
                guard let child = frame.remaining.popFirst() else {
                    guard let parent = parents.popLast() else { return }
                    paragraph.space(frame.trailingPadding, style: frame.style)
                    paragraph.space(frame.trailingMargin, style: parent.style)
                    if let close = frame.close { paragraph.control(close, style: parent.style) }
                    frame = parent
                    continue
                }
                try SVGResourceBudget.check()
                let style = frame.style
                switch child {
                case .text(let text):
                    if style.size > 0 { try paragraph.append(text, style: style) }
                case .lineBreak:
                    paragraph.lineBreak(style: style)
                case .element(let element):
                    if element.display == .inline {
                        let nested = try openInline(element, style: style, width: width)
                        parents.append(frame)
                        frame = nested
                    } else if frame.embed && (element.display == .inlineBlock || element.display == .inlineFlex) {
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

        private mutating func openInline(_ element: DOM.Label, style: Style, width: Float) throws -> InlineFrame {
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
            return InlineFrame(
                remaining: element.children[...],
                style: inherited,
                embed: true,
                trailingPadding: rtl ? padding.left : padding.right,
                trailingMargin: rtl ? margin.left : margin.right,
                close: controls?.close
            )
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
            return element.unicodeBidi.controls(rtl: direction == .rtl, automatic: direction == .auto)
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
