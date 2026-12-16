// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import Foundation
import SwiftDrawDOM

extension LayerTree.Builder {
    /// A single bounded, synchronous layout pass per foreignObject. Fonts and intermediate Core Text
    /// objects live only for this pass. Its output is an ordinary, resolution-independent display list.
    final class LabelLayout {
        let builder: LayerTree.Builder
        var fonts = [FontKey: Font]()
        private(set) var fontUsage: LayerTree.Builder.FontUsage?
        var colorGlyphs = ColorGlyphCache()
        var textBoxes = [ObjectIdentifier: TextBox]()
        var remainingLines = 4096
        var remainingGlyphs = 65536

        init(builder: LayerTree.Builder) {
            self.builder = builder
        }

        func layer(for object: DOM.ForeignObject, content: DOM.Label, state: State) throws -> LayerTree.Layer {
            if builder.fonts.hasSubsets { fontUsage = try usage(in: content) }
            let available = LayerTree.Size(object.width, object.height)
            let style = Style(
                document: builder.document,
                metrics: state.metrics,
                color: state.color,
                spacing: state.letterSpacing,
                visible: state.visibility == .visible,
                language: state.language
            )
            let box = try layout(content, parent: style, available: available)
            try drawText(in: box.layer, offset: 0)
            return box.placed(x: object.x, y: object.y)
        }

        /// The XHTML parser has already bounded depth, nodes and bytes.
        /// Preserve inline adjacency for marks that compose across a span.
        private func usage(in content: DOM.Label) throws -> LayerTree.Builder.FontUsage {
            var pending = [DOM.Label.Node.element(content)]
            var text = ""
            while let node = pending.popLast() {
                switch node {
                case .text(let string):
                    try SVGResourceBudget.charge(.work, 8 * string.utf8.count)
                    text += string
                case .element(let element):
                    try SVGResourceBudget.charge(.work, 1 + element.children.count)
                    pending.append(contentsOf: element.children.reversed())
                case .lineBreak:
                    text += "\n"
                }
            }
            return LayerTree.Builder.FontUsage(text)
        }

        struct Style {
            let document: DOM.DocumentLengths
            var family: [DOM.FontFamily] { metrics.family }
            var metrics: DOM.FontMetrics
            var size: Float { metrics.size }
            var weight: Int { metrics.weight }
            var slant: DOM.FontStyle { metrics.style }
            var color: DOM.Color
            var spacing: Float
            var visible: Bool
            var language: String?
            var align = DOM.Label.Alignment.start
            var direction = DOM.Label.Direction.ltr
            var whiteSpace = DOM.Label.WhiteSpace.normal
            var breakWords = false
            var underline = false
            var strike = false
            var rise: Float = 0
            var background: DOM.Color?
            var backgroundTop: Float = 0
            var backgroundBottom: Float = 0
            var opacity: Float = 1

            func inheriting(_ label: DOM.Label) throws -> Style {
                var style = self
                style.metrics = metrics.applying(
                    size: label.fontSize,
                    lineHeight: label.lineHeight,
                    family: label.fontFamily,
                    weight: label.fontWeight,
                    style: label.fontStyle,
                    in: document
                )
                guard !style.metrics.sizeOverflow, style.size.isFinite, (0...4096).contains(style.size) else {
                    throw LabelIssue("label exceeds the font size limit")
                }
                if let color = label.color, color != .currentColor { style.color = color }
                if let spacing = label.letterSpacing { style.spacing = try style.length(spacing, basis: style.size) }
                guard style.spacing.isFinite, abs(style.spacing) <= 1_048_576 else {
                    throw LabelIssue("invalid label letter spacing")
                }
                if case .points(let height) = style.metrics.height, !height.isFinite || height > 1_048_576 {
                    throw LabelIssue("invalid label dimension")
                }
                if let visible = label.visible { style.visible = visible }
                if let align = label.align { style.align = align }
                if let direction = label.direction { style.direction = direction }
                if let language = label.language { style.language = language.isEmpty ? nil : language }
                if let whiteSpace = label.whiteSpace { style.whiteSpace = whiteSpace }
                if let breakWords = label.breakWords { style.breakWords = breakWords }
                if let underline = label.underline { style.underline = underline }
                if let strike = label.strike { style.strike = strike }
                if label.display == .inline {
                    style.opacity *= label.opacity
                    if let background = label.background { style.background = background }
                    switch label.vertical {
                    // HTML script offsets use the parent's em plus a CSS pixel of separation.
                    case .superscript: style.rise += size / 3 + 1
                    case .sub: style.rise -= size / 5 + 1
                    default: break
                    }
                }
                return style
            }

            func length(_ value: DOM.DashLength, basis: Float) throws -> Float {
                let result: Float
                switch value {
                case .em(let em): result = em * size
                case .absolute(let length): result = length
                case .percentage(let percent): result = percent * basis / 100
                case .document(let length):
                    guard let resolved = length.resolve(in: document, font: metrics) else {
                        throw LabelIssue("invalid label dimension")
                    }
                    result = resolved
                }
                guard result.isFinite, abs(result) <= 1_048_576 else {
                    throw LabelIssue("invalid label dimension")
                }
                return result
            }

            func horizontalOffset(_ free: Float, rtl: Bool) -> Float {
                switch align {
                case .center: return free / 2
                case .left: return 0
                case .right: return free
                case .start: return rtl ? free : 0
                case .end: return rtl ? 0 : free
                }
            }
        }

        struct Insets {
            var top: Float
            let right: Float
            var bottom: Float
            let left: Float
            var width: Float { left + right }
            var height: Float { top + bottom }

            init(_ insets: DOM.Label.Insets, style: Style, width: Float) throws {
                // CSS 2.1 §8: percentages on all four sides refer to the containing block's width.
                self.top = try style.length(insets.top, basis: width)
                self.right = try style.length(insets.right, basis: width)
                self.bottom = try style.length(insets.bottom, basis: width)
                self.left = try style.length(insets.left, basis: width)
            }
        }

        struct Box {
            let layer: LayerTree.Layer
            let width: Float
            let height: Float
            var inline = false
            var direction: DOM.Label.Direction?
            var blockMargins: Insets?
            var marginAdjustment: Float = 0
            var baseline: Float?

            func placed(x: Float, y: Float) -> LayerTree.Layer {
                if x != 0 || y != 0 {
                    layer.transform.insert(.translate(tx: x, ty: y), at: 0)
                }
                return layer
            }
        }

        func newLayer() throws -> LayerTree.Layer {
            guard SVGResourceBudget.consume(.layers, 1) else {
                try SVGResourceBudget.check()
                throw LabelIssue("label exceeds the layer limit")
            }
            return LayerTree.Layer()
        }

        func rectangle(_ rect: LayerTree.Rect, color: DOM.Color, style: Style) -> LayerTree.Layer.Contents {
            var state = State()
            state.fill = .color(color)
            state.fillOpacity = style.opacity
            state.color = style.color
            return builder.makeShapeContents(from: .rect(within: rect, radii: .zero), with: state)
        }
    }
}

extension LayerTree.Builder.LabelLayout {
    private struct Axis {
        let fixed: Float?
        let minimum: Float
        let maximum: Float

        init(
            length: DOM.DashLength?,
            minLength: DOM.DashLength?,
            maxLength: DOM.DashLength?,
            style: Style,
            basis: Float,
            border: Float,
            root: Bool
        ) throws {
            func resolve(_ value: DOM.DashLength) throws -> Float {
                max(0, try style.length(value, basis: basis) - border)
            }
            self.fixed = root ? basis : try length.map(resolve)
            self.minimum = try minLength.map(resolve) ?? 0
            self.maximum = try maxLength.map(resolve) ?? .greatestFiniteMagnitude
        }

        func resolve(_ proposed: Float) -> Float {
            max(minimum, min(maximum, fixed ?? proposed))
        }
    }

    /// Parent dimensions flow down the box tree. Intrinsic sizes and
    /// baselines return up the tree before any containing paragraph
    /// shapes its attachment runs. Keep those dependencies on the heap.
    /// A full XHTML label may have 32 nested inline blocks. Recursing
    /// through both layout and Core Text for each one can exhaust the
    /// stack on a worker thread.
    private struct Frame {
        let label: DOM.Label
        let style: Style
        let margin: Insets
        let padding: Insets
        let x: Axis
        let y: Axis
        let flex: Bool
        let row: Bool
        let inline: Bool
        let shrink: Bool
        let passThrough: Bool
        let available: LayerTree.Size
        let items: [Flow.Item]

        var fitChildren: Bool { shrink || flex }
    }

    /// Resume the interrupted item after the child completes. Keeping
    /// one cursor per level avoids a second list of all pending siblings
    /// and preserves which content is charged first when a switch falls
    /// back before reaching the end of a label.
    private final class Cursor {
        let frame: Frame
        var children = [Box]()
        var paragraph: Composition?

        init(_ frame: Frame) {
            self.frame = frame
        }
    }

    private func layout(_ label: DOM.Label, parent: Style, available: LayerTree.Size) throws -> Box {
        let root = try prepare(label, parent: parent, available: available, fit: false, root: true)
        var path = [Cursor(root)]
        while let cursor = path.last {
            try SVGResourceBudget.check()
            let frame = cursor.frame
            let index = cursor.children.count
            if index == frame.items.count {
                let result = try place(frame, children: &cursor.children)
                path.removeLast()
                guard let enclosing = path.last else { return result }
                if let paragraph = enclosing.paragraph {
                    try paragraph.attach(result)
                } else {
                    enclosing.children.append(result)
                }
                continue
            }
            let child: DOM.Label
            let inherited: Style
            let fit: Bool
            switch frame.items[index] {
            case .block(let block, let style):
                child = block
                inherited = style
                fit = frame.fitChildren
            case .inline(let runs):
                let paragraph = cursor.paragraph ?? Composition(runs, style: frame.style)
                guard let (element, style) = try nextAttachment(in: paragraph) else {
                    let box = try typeset(
                        paragraph,
                        style: frame.style,
                        width: frame.available.width,
                        fit: frame.fitChildren
                    )
                    cursor.paragraph = nil
                    cursor.children.append(box)
                    continue
                }
                cursor.paragraph = paragraph
                child = element
                inherited = style
                fit = true
            }
            let next = try prepare(child, parent: inherited, available: frame.available, fit: fit, root: false)
            path.append(Cursor(next))
        }
        throw LabelIssue("incomplete label layout")
    }

    private func prepare(
        _ label: DOM.Label,
        parent: Style,
        available: LayerTree.Size,
        fit: Bool,
        root: Bool
    ) throws -> Frame {
        let style = try parent.inheriting(label)
        let margin = try Insets(label.margin, style: style, width: available.width)
        let padding = try Insets(label.padding, style: style, width: available.width)
        let x = try Axis(
            length: label.width,
            minLength: label.minWidth,
            maxLength: label.maxWidth,
            style: style,
            basis: available.width,
            border: label.borderBox ? padding.width : 0,
            root: root
        )
        let y = try Axis(
            length: label.height,
            minLength: label.minHeight,
            maxLength: label.maxHeight,
            style: style,
            basis: available.height,
            border: label.borderBox ? padding.height : 0,
            root: root
        )
        let flex = label.display == .flex || label.display == .inlineFlex
        let row = flex && !label.flexDirection.isColumn
        let inline = label.display == .inlineBlock || label.display == .inlineFlex
        let table = label.display == .tableCell || label.display == .table
        let shrink = (fit || inline || table) && x.fixed == nil
        let proposed = LayerTree.Size(
            x.resolve(available.width - padding.width - margin.width),
            y.resolve(available.height - padding.height - margin.height)
        )

        var flow = Flow()
        try flow.collect(label.children, style: style, width: proposed.width, flex: flex)
        flow.flush()
        return Frame(
            label: label,
            style: style,
            margin: margin,
            padding: padding,
            x: x,
            y: y,
            flex: flex,
            row: row,
            inline: inline,
            shrink: shrink,
            passThrough: !root && !fit && label.display == .block && !label.clip,
            available: proposed,
            items: flow.items
        )
    }

    private func place(_ plan: Frame, children: inout [Box]) throws -> Box {
        let label = plan.label
        let style = plan.style
        var margin = plan.margin
        let padding = plan.padding
        let x = plan.x
        let y = plan.y
        let row = plan.row
        let flex = plan.flex
        let inline = plan.inline
        var intrinsic = children.reduce(LayerTree.Size.zero) { size, child in
            LayerTree.Size(
                row ? size.width + child.width : max(size.width, child.width),
                row ? max(size.height, child.height) : size.height + child.height
            )
        }
        if !flex {
            let passThrough = plan.passThrough
            intrinsic.height += Self.collapseMargins(
                of: &children,
                into: &margin,
                top: passThrough && padding.top == 0,
                bottom: passThrough && padding.bottom == 0 && y.fixed == nil && y.minimum == 0
            )
        }
        let width = x.resolve(plan.shrink ? intrinsic.width : plan.available.width)
        let height = y.resolve(intrinsic.height)
        let frame = LayerTree.Rect(x: 0, y: 0, width: width + padding.width, height: height + padding.height)
        let layer = try newLayer()
        if margin.left != 0 || margin.top != 0 {
            layer.transform = [.translate(tx: margin.left, ty: margin.top)]
        }
        layer.opacity = label.opacity
        if style.visible, let background = label.background, frame.width > 0, frame.height > 0 {
            layer.appendContents(rectangle(frame, color: background, style: style))
        }
        if label.clip {
            layer.clip = [.init(shape: .rect(within: frame, radii: .zero), transform: .identity)]
        }
        let main = FlexAxis(horizontal: row, direction: style.direction, reversed: label.flexDirection.isReversed)
        let cross = FlexAxis(horizontal: !row, direction: style.direction)
        let backwards = flex && main.backwards
        var offset: Float = 0
        if flex {
            let length = row ? intrinsic.width : intrinsic.height
            offset = main.offset(label.justifyContent, free: (row ? width : height) - length)
            if backwards { offset += length }
        } else if !inline && label.vertical == .middle {
            offset = (height - intrinsic.height) / 2
        } else if !inline && label.vertical == .bottom {
            offset = height - intrinsic.height
        }
        var lastBaseline: Float?
        for child in children {
            offset += child.marginAdjustment
            // Walking the cursor backwards keeps the children in paint order and
            // leaves each child's own text direction intact.
            let advance = row ? child.width : child.height
            if backwards { offset -= advance }
            var across: Float = 0
            if flex {
                across = cross.offset(
                    label.alignItems,
                    free: row ? height - child.height : width - child.width,
                    item: child.direction
                )
            } else if child.inline {
                across = style.horizontalOffset(width - child.width, rtl: style.direction == .rtl)
            }
            let x = padding.left + (row ? offset : across)
            let y = padding.top + (row ? across : offset)
            if let baseline = child.baseline { lastBaseline = margin.top + y + baseline }
            layer.appendContents(.layer(child.placed(x: x, y: y)))
            if !backwards { offset += advance }
        }
        return Box(
            layer: layer,
            width: frame.width + margin.width,
            height: frame.height + margin.height,
            inline: inline,
            direction: style.direction,
            blockMargins: label.display == .block ? margin : nil,
            baseline: label.clip ? nil : lastBaseline
        )
    }

    /// Adjacent margins in normal block flow share one gap. With no intervening padding or
    /// formatting context, the first and last child margins move outside their parent's background.
    private static func collapseMargins(
        of boxes: inout [Box],
        into margin: inout Insets,
        top: Bool,
        bottom: Bool
    ) -> Float {
        func collapsed(_ a: Float, _ b: Float) -> Float {
            max(0, a, b) + min(0, a, b)
        }
        var adjustment: Float = 0
        if top, let first = boxes.first?.blockMargins {
            margin.top = collapsed(margin.top, first.top)
            boxes[0].marginAdjustment -= first.top
            adjustment -= first.top
        }
        if bottom, let last = boxes.last?.blockMargins {
            margin.bottom = collapsed(margin.bottom, last.bottom)
            adjustment -= last.bottom
        }
        for index in boxes.indices.dropFirst() {
            guard let before = boxes[index - 1].blockMargins?.bottom, let after = boxes[index].blockMargins?.top
            else { continue }
            let change = collapsed(before, after) - before - after
            boxes[index].marginAdjustment += change
            adjustment += change
        }
        return adjustment
    }

    /// CSS Flexbox §5.1 and Box Alignment §4.1. Reversing the main axis swaps the flex
    /// edges only. The logical start still follows the writing direction.
    private struct FlexAxis {
        let horizontal: Bool
        let direction: DOM.Label.Direction
        var reversed = false

        var backwards: Bool { (horizontal && direction == .rtl) != reversed }

        /// Physical offset from the left or top of the padded content area. Negative free
        /// space lets diagrams.net center a multiline label in a one-pixel high box.
        func offset(_ alignment: DOM.Label.FlexAlignment, free: Float, item: DOM.Label.Direction? = nil) -> Float {
            switch alignment {
            case .center: return free / 2
            case .flexStart: return backwards ? free : 0
            case .flexEnd: return backwards ? 0 : free
            case .start: return horizontal && direction == .rtl ? free : 0
            case .end: return horizontal && direction == .rtl ? 0 : free
            case .selfStart: return horizontal && (item ?? direction) == .rtl ? free : 0
            case .selfEnd: return horizontal && (item ?? direction) == .rtl ? 0 : free
            case .left: return 0
            case .right: return horizontal ? free : 0
            }
        }
    }
}
#endif
