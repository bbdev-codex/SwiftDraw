// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

import Foundation

extension XMLParser {
    /// Retain only what the label layout can use. Selector matching, specificity, source order and
    /// parsing of colors, units and fonts are shared with SVG presentation properties.
    static func labelDeclarations(_ declarations: [CSSDeclaration]) -> [CSSDeclaration] {
        expandingShorthands(declarations, includingLineHeight: true).filter {
            $0.name.hasPrefix("--") || labelProperties.contains($0.name)
        }
    }

    private static let labelProperties: Set<String> = [
        "font-family", "font-size", "font-style", "font-weight", "color", "letter-spacing",
        "line-height", "white-space", "word-wrap", "overflow-wrap", "word-break", "direction",
        "text-align", "text-decoration", "text-decoration-line", "text-shadow", "vertical-align", "visibility",
        "unicode-bidi",
        "width", "height", "x", "y", "max-width", "max-height", "min-width", "min-height",
        "padding", "padding-left", "padding-top", "padding-right", "padding-bottom",
        "margin", "margin-left", "margin-top", "margin-right", "margin-bottom",
        "display", "overflow", "background", "background-color", "background-image", "box-sizing",
        "align-items", "justify-content", "flex-direction", "opacity", "position", "transform", "writing-mode",
    ]

    static func labelClips(_ value: String) -> Bool {
        ["clip", "hidden", "auto", "scroll"].contains(value.lowercased())
    }
}

extension XMLParser.LabelParser {
    /// Diagnose only winning declarations. A stylesheet can use a complex layout elsewhere,
    /// then override it for one label, or hide the unsupported subtree altogether.
    private struct LayoutCheck {
        var display: String?
        var positioned = false
        var transformed = false
        var verticalWriting = false
        var backgroundImage = false
        var textShadow = false

        func finish(_ label: DOM.Label, in object: DOM.ForeignObject) {
            if let display {
                guard let mode = DOM.Label.Display(rawValue: display) else {
                    object.unsupportedReason = "unsupported XHTML layout"
                    return
                }
                label.display = mode
            }
            guard label.display != .none else { return }
            if positioned || transformed || verticalWriting || backgroundImage {
                object.unsupportedReason = "unsupported XHTML positioning or imagery"
            } else if textShadow {
                object.warning = "text shadows are omitted"
            }
        }
    }

    func style(
        _ label: DOM.Label,
        from element: XML.Element,
        scope: Scope,
        variables: inout [String: String],
        geometry: (String, String) -> Void = { _, _ in }
    ) throws {
        guard object.unsupportedReason == nil else { return }
        var rules = xml.styleContext.matcher?.labelStyles(of: element) ?? []
        if let style = element.attributes["style"] {
            guard try charge(style.utf8.count) else { return }
            let inline = XMLParser.parseCSSDeclarations(XMLParser.removeCSSComments(from: style))
            rules.append(XMLParser.labelDeclarations(inline))
        }
        var declarations = [XMLParser.CSSDeclaration]()
        var important = [XMLParser.CSSDeclaration]()
        for rule in rules {
            for property in rule {
                guard try charge(property.name.utf8.count + property.value.utf8.count) else { return }
                if property.important {
                    important.append(property)
                } else {
                    declarations.append(property)
                }
            }
        }
        declarations += important
        for property in declarations where property.name.hasPrefix("--") {
            variables[property.name] = property.value
        }
        if let direction = element.attributes["direction"] {
            label.direction = .init(rawValue: direction)
        }
        var layout = LayoutCheck()
        for property in declarations where !property.name.hasPrefix("--") {
            guard let value = resolve(property.value, variables: variables) else { continue }
            if value != property.value, try !charge(value.utf8.count) { return }
            if applyParagraph(property.name, value: value, to: label) { continue }
            switch scope {
            case .ancestor:
                break
            case .container:
                switch property.name {
                case "x", "y", "width", "height": geometry(property.name, value)
                case "overflow": label.clip = XMLParser.labelClips(value)
                case "background", "background-color", "background-image":
                    applyBackground(property.name, value: value, to: label, layout: &layout)
                default: break
                }
            case .html:
                apply(property.name, value: value, to: label, layout: &layout)
            }
        }
        layout.finish(label, in: object)
    }

    private func charge(_ amount: Int) throws -> Bool {
        remainingStyleBytes -= amount
        guard remainingStyleBytes >= 0 else {
            object.unsupportedReason = "label exceeds the style limit"
            return false
        }
        if !SVGResourceBudget.spend(amount) { try SVGResourceBudget.check() }
        return true
    }

    /// Whole-value CSS variables, including the fallback used by diagrams.net. Resolve at most
    /// eight references and never concatenate substitutions or evaluate arbitrary CSS expressions.
    private func resolve(_ value: String, variables: [String: String]) -> String? {
        var resolved = value
        for _ in 0..<8 {
            guard resolved.hasPrefix("var("), resolved.hasSuffix(")") else { return resolved }
            let parts = resolved.dropFirst(4).dropLast().split(separator: ",", maxSplits: 1)
            guard let name = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
            if let variable = variables[name] {
                resolved = variable
            } else if parts.count == 2 {
                resolved = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                return nil
            }
        }
        return nil
    }

    private func applyParagraph(_ property: String, value: String, to label: DOM.Label) -> Bool {
        switch property {
        case "text-align":
            if let align = DOM.Label.Alignment(rawValue: value.lowercased()) { label.align = align }
        case "white-space":
            if let whiteSpace = DOM.Label.WhiteSpace(rawValue: value.lowercased()) { label.whiteSpace = whiteSpace }
        case "line-height":
            if value == "normal" {
                label.lineHeight = .normal
            } else if let scale = Float(value), scale.isFinite, scale >= 0 {
                label.lineHeight = .multiplier(scale)
            } else if let length = XMLParser.parseDashLength(value), !length.isNegative {
                label.lineHeight = .length(length)
            }
        case "direction":
            if let direction = DOM.Label.Direction(rawValue: value.lowercased()) { label.direction = direction }
        case "word-wrap", "overflow-wrap", "word-break":
            label.breakWords = ["break-word", "break-all", "anywhere"].contains(value)
        case "text-decoration", "text-decoration-line":
            label.underline = value.contains("underline")
            label.strike = value.contains("line-through")
        default:
            return false
        }
        return true
    }

    private func apply(_ property: String, value: String, to label: DOM.Label, layout: inout LayoutCheck) {
        switch property {
        case "font-family":
            if let family = try? XMLParser.ValueParser().parseFontFamily(value), !family.isEmpty {
                label.fontFamily = family
            }
        case "font-size":
            if let size = DOM.FontSize(value) { label.fontSize = size }
        case "font-weight":
            if let weight = DOM.FontWeight(value) { label.fontWeight = weight }
        case "font-style":
            if let style = DOM.FontStyle(value) { label.fontStyle = style }
        case "color":
            if let color = try? xml.parseFill(value).getColor() { label.color = color }
        case "letter-spacing":
            if let spacing = XMLParser.parseSpacing(value) { label.letterSpacing = spacing }
        case "unicode-bidi":
            if let bidi = DOM.Label.UnicodeBidi(rawValue: value.lowercased()) { label.unicodeBidi = bidi }
        case "display":
            layout.display = value.lowercased()
        case "vertical-align":
            if let alignment = DOM.Label.Vertical(rawValue: value.lowercased()) { label.vertical = alignment }
        case "visibility":
            label.visible = value == "visible"
        case "box-sizing":
            label.borderBox = value == "border-box"
        case "width": label.width = length(value)
        case "height": label.height = length(value)
        case "max-width": label.maxWidth = length(value)
        case "max-height": label.maxHeight = length(value)
        case "min-width": label.minWidth = length(value)
        case "min-height": label.minHeight = length(value)
        case "margin", "margin-top", "margin-right", "margin-bottom", "margin-left":
            applyInset(property, value: value, to: &label.margin)
        case "padding", "padding-top", "padding-right", "padding-bottom", "padding-left":
            applyInset(property, value: value, to: &label.padding)
        case "overflow":
            label.clip = XMLParser.labelClips(value)
        case "background", "background-color", "background-image":
            applyBackground(property, value: value, to: label, layout: &layout)
        case "opacity":
            if let opacity = XMLParser.parseOpacity(value) { label.opacity = opacity }
        case "align-items":
            if let alignment = flexAlignment(value), alignment != .left, alignment != .right {
                label.alignItems = alignment
            }
        case "justify-content":
            if let alignment = flexAlignment(value), alignment != .selfStart, alignment != .selfEnd {
                label.justifyContent = alignment
            }
        case "flex-direction":
            if let direction = DOM.Label.FlexDirection(rawValue: value.lowercased()) {
                label.flexDirection = direction
            }
        case "transform": layout.transformed = value.lowercased() != "none"
        case "position": layout.positioned = ["absolute", "fixed"].contains(value.lowercased())
        case "writing-mode": layout.verticalWriting = value.lowercased() != "horizontal-tb"
        case "text-shadow": layout.textShadow = value.lowercased() != "none"
        default:
            break
        }
    }

    private func applyBackground(_ property: String, value: String, to label: DOM.Label, layout: inout LayoutCheck) {
        if property == "background-image" {
            layout.backgroundImage = value.lowercased() != "none"
            return
        }
        // The shorthand resets the image. A background-color declaration leaves it intact.
        if property == "background" {
            let shorthand = value.lowercased()
            layout.backgroundImage = ["url(", "gradient(", "image(", "image-set(", "cross-fade("]
                .contains(where: { shorthand.contains($0) })
            if shorthand == "none" {
                label.background = nil
                return
            }
        }
        if let color = try? xml.parseFill(value).getColor() {
            label.background = color
        }
    }

    private func length(_ value: String) -> DOM.DashLength? {
        guard let length = XMLParser.parseDashLength(value), !length.isNegative else { return nil }
        return length
    }

    private func applyInset(_ property: String, value: String, to inset: inout DOM.Label.Insets) {
        let tokens = value.split(whereSeparator: \.isWhitespace)
        guard (1...4).contains(tokens.count) else { return }
        let lengths = tokens.compactMap { XMLParser.parseDashLength(String($0)) }
        guard lengths.count == tokens.count else { return }
        if property.hasPrefix("padding"), lengths.contains(where: \.isNegative) { return }
        switch property.split(separator: "-").last {
        case "top": inset.top = lengths[0]
        case "right": inset.right = lengths[0]
        case "bottom": inset.bottom = lengths[0]
        case "left": inset.left = lengths[0]
        default:
            inset.top = lengths[0]
            inset.right = lengths.count > 1 ? lengths[1] : lengths[0]
            inset.bottom = lengths.count > 2 ? lengths[2] : lengths[0]
            inset.left = lengths.count > 3 ? lengths[3] : inset.right
        }
    }

    private func flexAlignment(_ value: String) -> DOM.Label.FlexAlignment? {
        // diagrams.net emits 'unsafe center' when a label should straddle a one-pixel box.
        guard let keyword = value.split(whereSeparator: \.isWhitespace).last?.lowercased() else { return nil }
        if keyword == "normal" || keyword == "stretch" { return .flexStart }
        return DOM.Label.FlexAlignment(rawValue: keyword)
    }
}
