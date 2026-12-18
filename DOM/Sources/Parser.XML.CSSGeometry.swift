// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

extension XMLParser {
    static let geometryProperties: Set<String> = ["x", "y", "width", "height", "cx", "cy", "r", "rx", "ry"]

    /// Keep selector matching and XML identifiers on the authored values.
    /// In particular, style substitution must never rewrite an image source,
    /// local fragment, accessibility label, path command or metadata.
    static let presentationProperties: Set<String> = [
        "opacity", "display", "visibility", "color", "stroke", "stroke-width", "stroke-opacity",
        "stroke-linecap", "stroke-linejoin", "stroke-miterlimit", "stroke-dasharray", "stroke-dashoffset",
        "fill", "fill-opacity", "fill-rule", "font-family", "font-size", "font-weight", "font-style",
        "text-anchor", "text-decoration", "text-decoration-line", "writing-mode", "text-orientation",
        "glyph-orientation-vertical", "direction", "unicode-bidi", "dominant-baseline", "alignment-baseline",
        "baseline-shift", "letter-spacing", "word-spacing", "white-space", "transform", "transform-box",
        "transform-origin",
        "clip-path", "clip-rule", "mask", "mask-type", "color-interpolation", "filter", "overflow",
        "marker-start", "marker-mid", "marker-end", "paint-order", "shape-rendering", "stop-color",
        "stop-opacity", "flood-color", "flood-opacity", "lighting-color", "vector-effect",
    ]

    /// With those that only a style sheet or `style` attribute can set
    static let stylesheetProperties = presentationProperties.union([
        "background-color", "isolation", "line-height", "mix-blend-mode", "text-transform",
    ])

    func presentationValues(of element: XML.Element) -> [String: String] {
        var values = element.attributes
        if !element.children.isEmpty { values.merge(Self.settledAttributes(of: element)) { $1 } }
        substitutePresentationValues(in: &values, for: element)
        return values
    }

    func substitutePresentationValues(in values: inout [String: String], for element: XML.Element) {
        guard let matcher = styleContext.matcher else { return }
        for (name, value) in values {
            // Exclude data URLs and large path data before scanning the value.
            guard name != "href", name != "xlink:href", name != "style", name != "d", name != "points",
                CustomProperties.usesVariables(value) || CSSMath.isUsed(in: value),
                Self.presentationProperties.contains(name) || acceptsGeometry(name, on: element.name)
            else { continue }
            if acceptsGeometry(name, on: element.name) {
                let authored = CSSDeclaration(name: name, value: value, important: false)
                values[name] = matcher.resolve(authored, for: element).flatMap {
                    Self.geometryValue($0, on: element.name)
                }
            } else {
                values[name] = matcher.substitute(value, for: element)
            }
        }
    }

    /// SVG 2 §7. Positions on text and stops, gradient radii and filter bounds
    /// are not these CSS properties. Keep the legacy inline sizing of use,
    /// symbol and nested viewports in the raw attribute parser.
    private func acceptsGeometry(_ name: String, on element: String) -> Bool {
        switch element {
        case "rect": return ["x", "y", "width", "height", "rx", "ry"].contains(name)
        case "circle": return name == "cx" || name == "cy" || name == "r"
        case "ellipse": return name == "cx" || name == "cy" || name == "rx" || name == "ry"
        case "svg":
            if lengthContext.viewports.isEmpty && (name == "width" || name == "height") { return true }
            return name == "x" || name == "y"
        case "image", "foreignObject": return name == "x" || name == "y" || name == "width" || name == "height"
        default: return false
        }
    }

    /// Preserve units through the cascade. The length parser will resolve them
    /// using the element's own computed font, viewport and writing mode.
    func applyGeometry(of element: XML.Element, to style: inout [String: String]) {
        guard let matcher = styleContext.matcher else { return }
        switch element.name {
        case "rect", "circle", "ellipse", "image", "foreignObject", "svg": break
        default: return
        }
        var rules = matcher.geometryStyles(of: element)
        if !style.isEmpty, let text = element.attributes["style"] {
            let keys = style.keys.filter { acceptsGeometry($0.lowercased(), on: element.name) }
            if !keys.isEmpty {
                for key in keys { style[key] = nil }
                rules.append(Self.parseCSSDeclarations(Self.removeCSSComments(from: text)))
            }
        }
        let settled = matcher.settledStyle(of: element)
        if !settled.isEmpty { rules.append(settled) }
        var important = Set<String>()
        for rule in rules {
            // A mixed geometry rule can contain thousands of declarations
            // for other element types or properties already marked important.
            guard SVGResourceBudget.spend(8 * rule.count) else { return }
            for declaration in rule {
                let name = declaration.name
                guard acceptsGeometry(name, on: element.name), declaration.important || !important.contains(name) else {
                    continue
                }
                guard SVGResourceBudget.spend(name.utf8.count + declaration.value.utf8.count) else { return }
                guard let resolved = matcher.resolve(declaration, for: element),
                    let length = Self.geometryValue(resolved, on: element.name)
                else { continue }
                if declaration.important { important.insert(name) }
                style[name] = length
            }
        }
    }

    private static func geometryValue(_ property: CSSDeclaration, on element: String) -> String? {
        let name = property.name
        let value = property.value
        if let length = parseDashLength(value),
            !length.isNegative || name == "cx" || name == "cy" || name == "x" || name == "y"
        {
            return value
        }
        // SwiftDraw fork change. Terms with unlike units resolve with the element, in `resolvedDimension`.
        if CSSMath.isUsed(in: value), CSSMath.isLength(value) { return value }
        // None of the geometry properties inherits. An invalid computed
        // value resets the winning property, including any XML hint below it.
        guard property.computed || value.lowercased() == "auto" else { return nil }
        switch name {
        case "rx", "ry": return "auto"
        case "width", "height": return element == "rect" || element == "foreignObject" ? "0" : ""
        default: return property.computed ? "0" : nil
        }
    }
}
