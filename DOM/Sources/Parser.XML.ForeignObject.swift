// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

import Foundation

extension XMLParser {
    func parseForeignObject(_ element: XML.Element, _ attributes: Attributes) throws -> DOM.ForeignObject {
        let object = DOM.ForeignObject()
        let parser = LabelParser(xml: self, object: object)
        let container = DOM.Label()
        container.display = .block

        // Normal SVG inheritance (color, font family, size, weight, visibility, etc.) is handled by
        // the layer builder. Keep the additional paragraph properties inherited through SVG ancestors.
        var ancestors = [XML.Element]()
        var ancestor = styleContext.matcher?.parent(of: element)
        while let current = ancestor {
            ancestors.append(current)
            ancestor = styleContext.matcher?.parent(of: current)
        }
        // Even without stylesheets this paragraph walk repeats for every
        // label below a chain of ordinary (non-recursive) SVG groups.
        try SVGResourceBudget.charge(.work, 8 * ancestors.count)
        for ancestor in ancestors.reversed() {
            try parser.style(container, from: ancestor, scope: .ancestor)
        }
        // Safari clips the embedding viewport by default. The XHTML boxes inside it use
        // visible overflow by default, and diagrams.net sets visible on the viewport too.
        container.clip = element.attributes["overflow"].map(Self.labelClips) ?? true
        try parser.style(container, from: element, scope: .container)
        object.x = parseDefaultedLength(attributes, "x", .horizontal) ?? 0
        object.y = parseDefaultedLength(attributes, "y", .vertical) ?? 0
        object.width = max(0, parseDefaultedLength(attributes, "width", .horizontal) ?? 0)
        object.height = max(0, parseDefaultedLength(attributes, "height", .vertical) ?? 0)
        if let error = element.labelError {
            object.unsupportedReason = error
        } else {
            try parser.appendChildren(of: element, to: container)
        }
        if object.unsupportedReason == nil {
            object.content = container
        }
        return object
    }

    /// No URL attributes, code, or embedded resources are carried across the namespace boundary.
    final class LabelParser {
        enum Scope { case ancestor, container, html }

        let xml: XMLParser
        let object: DOM.ForeignObject
        var remainingStyleBytes = 262144

        init(xml: XMLParser, object: DOM.ForeignObject) {
            self.xml = xml
            self.object = object
        }

        func appendChildren(of element: XML.Element, to parent: DOM.Label) throws {
            let flex = parent.display == .flex || parent.display == .inlineFlex
            for node in element.nodes {
                guard object.unsupportedReason == nil else { return }
                try SVGResourceBudget.check()
                switch node {
                case .text(let text):
                    // Flexbox §4 omits whitespace-only text sequences, even with white-space:pre.
                    // Keep other spaces, including NBSP, and the spacing within a text item.
                    if flex, text.utf8.allSatisfy({ $0 == 9 || $0 == 10 || $0 == 12 || $0 == 13 || $0 == 32 }) {
                        continue
                    }
                    parent.children.append(.text(text))
                case .element(let child):
                    if child.attributes["hidden"] != nil { continue }
                    let label = DOM.Label()
                    label.language = XMLParser.language(in: child.attributes)
                    let name = child.name.lowercased()
                    let supported = defaults(for: name, attributes: child.attributes, label: label)
                    try style(label, from: child, scope: .html)
                    guard label.display != .none else { continue }
                    guard supported else {
                        object.unsupportedReason = "unsupported XHTML element"
                        return
                    }
                    if name == "br" {
                        parent.children.append(.lineBreak)
                    } else {
                        // Blockify only direct flex items after the cascade. An inline flex child
                        // still establishes a flex container for its own descendants.
                        if flex {
                            switch label.display {
                            case .inline, .inlineBlock, .tableCell: label.display = .block
                            case .inlineFlex: label.display = .flex
                            case .block, .flex, .table, .none: break
                            }
                        }
                        try appendChildren(of: child, to: label)
                        parent.children.append(.element(label))
                    }
                }
            }
        }

        private func defaults(for name: String, attributes: [String: String], label: DOM.Label) -> Bool {
            if let align = attributes["align"] { label.align = .init(rawValue: align.lowercased()) }
            if let direction = attributes["dir"], let dir = DOM.Label.Direction(rawValue: direction.lowercased()) {
                label.direction = dir
                label.unicodeBidi = .isolate
            }
            switch name {
            case "div", "body", "section", "article", "main":
                label.display = .block
            case "center":
                label.display = .block
                label.align = .center
            case "p", "pre":
                label.display = .block
                label.margin.top = .em(1)
                label.margin.bottom = .em(1)
                if name == "pre" {
                    label.whiteSpace = .pre
                    label.fontFamily = [.keyword(.monospace)]
                }
            case "a", "br", "span":
                break
            case "bdi":
                label.unicodeBidi = .isolate
                if label.direction == nil { label.direction = .auto }
            case "bdo":
                label.unicodeBidi = .isolateOverride
            case "b", "strong":
                label.fontWeight = .bolder
            case "i", "em", "cite", "var":
                label.fontStyle = .italic
            case "u", "ins":
                label.underline = true
            case "s", "strike", "del":
                label.strike = true
            case "sup", "sub":
                label.vertical = name == "sup" ? .superscript : .sub
                label.fontSize = .smaller
            case "small":
                label.fontSize = .smaller
            case "big":
                label.fontSize = .larger
            case "tt", "code", "samp", "kbd":
                label.fontFamily = [.keyword(.monospace)]
            case "mark":
                label.background = .keyword(.yellow)
                label.color = .keyword(.black)
            case "font":
                if let color = attributes["color"] { label.color = try? xml.parseFill(color).getColor() }
                if let face = attributes["face"] { label.fontFamily = try? ValueParser().parseFontFamily(face) }
                if let value = attributes["size"], let size = Int(value), (1...7).contains(size) {
                    let sizes: [DOM.Float] = [10, 13, 16, 18, 24, 32, 48]
                    label.fontSize = .length(sizes[size - 1])
                }
            default:
                return false
            }
            return true
        }
    }
}
