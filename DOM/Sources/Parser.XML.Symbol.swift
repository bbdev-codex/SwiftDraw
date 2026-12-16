//
//  Parser.XML.Symbol.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 15/11/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

import Foundation

extension XMLParser {

    func parseSymbol(_ e: XML.Element, _ att: any AttributeParser) throws -> DOM.Symbol {
        guard e.name == "symbol" else {
            throw Error.invalid
        }

        let symbol = DOM.Symbol()
        // an invalid viewBox is ignored, as on <svg> in browsers: the contents are drawn unscaled
        symbol.viewBox = try? parseViewBox(try att.parseString("viewBox"))
        symbol.preserveAspectRatio = parsePreserveAspectRatio(try? att.parseString("preserveAspectRatio"))
        symbol.refX = parseDefaultedLength(att, "refX", .horizontal)
        symbol.refY = parseDefaultedLength(att, "refY", .vertical)
        symbol.overflow = (try? att.parseString("overflow")).flatMap {
            DOM.Symbol.Overflow(rawValue: $0.trimmingCharacters(in: .whitespaces))
        }
        // SVG 2 §5.6: percentages resolve against the enclosing viewport
        symbol.x = parseDefaultedLength(att, "x", .horizontal)
        symbol.y = parseDefaultedLength(att, "y", .vertical)
        symbol.width = parseDefaultedLength(att, "width", .horizontal)
        symbol.height = parseDefaultedLength(att, "height", .vertical)

        // The contents resolve percentages against the symbol's viewport: its viewBox, or else the size
        // the <use> gives it. Lengths are resolved once, so that is the size every <use> of it agrees on.
        let id = e.attributes["id"]
        let enclosing = lengthContext.viewports.last
        let viewport =
            symbol.viewBox.map { Viewport(width: $0.width, height: $0.height) }
            ?? id.flatMap { lengthContext.symbolViewports[$0] }.map {
                Viewport(
                    width: $0.width ?? symbol.width ?? enclosing?.width ?? 0,
                    height: $0.height ?? symbol.height ?? enclosing?.height ?? 0
                )
            }
            ?? Viewport(
                width: symbol.width ?? enclosing?.width ?? 0,
                height: symbol.height ?? enclosing?.height ?? 0
            )
        lengthContext.viewports.append(viewport)
        defer { lengthContext.viewports.removeLast() }
        symbol.childElements = try parseGraphicsElements(e.children)
        return symbol
    }

    // SwiftDraw fork change. Only definitions collected away from their parent
    // need a second pass. Nested viewports use the same index during that pass.
    static func indexesFont(of name: String) -> Bool {
        switch name {
        case "defs", "marker", "pattern", "clipPath", "mask", "filter", "linearGradient", "radialGradient":
            return true
        default: return false
        }
    }

    // Determine each use's dimensions where it occurs.
    // Carry the enclosing font in the existing iterative walk so separately
    // collected definitions need no repeated walk up to the root.
    func indexDefinitionLengths(in root: XML.Element, hasStyles: Bool) throws {
        let rootFont = lengthContext.font
        defer { lengthContext.font = rootFont }
        var sizes = [String: (width: DOM.Coordinate?, height: DOM.Coordinate?)]()
        var ambiguous = Set<String>()
        var stack = root.children.map { ($0, rootFont) }
        while let (e, parent) = stack.popLast() {
            try SVGResourceBudget.check()
            let definition = e.name == "svg" || Self.indexesFont(of: e.name)
            if !definition && e.name != "use" && e.children.isEmpty { continue }
            let font = indexedFont(of: e, inheriting: parent, hasStyles: hasStyles)
            if definition { lengthContext.definitionFonts[ObjectIdentifier(e)] = font }
            for child in e.children { stack.append((child, font)) }
            guard e.name == "use",
                let href = e.attributes["href"] ?? e.attributes["xlink:href"],
                href.hasPrefix("#")
            else { continue }
            lengthContext.font = font
            let id = String(href.dropFirst())
            // Match parseUse's inline CSS precedence without allocating an
            // attribute parser for ordinary, unstyled use elements.
            let styled = e.attributes["style"] != nil ? (try? parseAttributes(e)) : nil
            func absolute(_ key: String, _ direction: LengthDirection) -> DOM.Coordinate?? {
                let value: String?
                if let styled {
                    value = try? styled.parseString(key)
                } else {
                    value = e.attributes[key]
                }
                guard let raw = value else { return .some(nil) }
                guard !raw.contains("%"), let value = try? resolveLength(raw, direction) else { return nil }
                return .some(value)
            }
            guard let width = absolute("width", .horizontal),
                let height = absolute("height", .vertical)
            else {
                ambiguous.insert(id)
                continue
            }
            if let existing = sizes[id], existing != (width, height) {
                ambiguous.insert(id)
            }
            sizes[id] = (width, height)
        }
        // Leave percentages and conflicting instance sizes for the symbol to size.
        lengthContext.symbolViewports = sizes.filter { !ambiguous.contains($0.key) }
    }

    private func indexedFont(of e: XML.Element, inheriting parent: DOM.FontMetrics, hasStyles: Bool) -> DOM.FontMetrics
    {
        let matched = hasStyles ? styleContext.matcher?.match(e, using: self) : nil
        let values = presentationValues(of: e)
        var attributes = DOM.PresentationAttributes()
        attributes.fontSize = values["font-size"].flatMap(DOM.FontSize.init)
        attributes.fontFamily = values["font-family"].flatMap { try? ValueParser().parseFontFamily($0) }
        attributes.fontWeight = values["font-weight"].flatMap(DOM.FontWeight.init)
        attributes.fontStyle = values["font-style"].flatMap(DOM.FontStyle.init)
        attributes.writingMode = values["writing-mode"].flatMap(DOM.WritingMode.init(css:))
        attributes.textOrientation =
            values["text-orientation"].flatMap(DOM.TextOrientation.init(css:))
            ?? values["glyph-orientation-vertical"].flatMap(DOM.TextOrientation.init(legacy:))
        guard matched != nil || e.attributes["style"] != nil else {
            return parent.applying(attributes, in: lengthContext.document)
        }
        return fontMetrics(
            attributes: attributes,
            style: parseStyleDeclarations(e, fontOnly: true),
            matched: matched,
            inheriting: parent
        )
    }

    /// The caller restores the returned value after parsing the definition.
    func useDefinitionFont(of e: XML.Element) -> DOM.FontMetrics {
        let previous = lengthContext.font
        if let indexed = lengthContext.definitionFonts[ObjectIdentifier(e)] {
            lengthContext.font = indexed
        }
        return previous
    }
}
