//
//  Parser.XML.StyleSheet.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 18/8/22.
//  Copyright 2022 Simon Whitty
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

    func findStyleElements(within element: XML.Element) -> [XML.Element] {
        // SwiftDraw fork change. Use iterative traversal and check work limits on the way down.
        var stack = Array(element.children.reversed())
        var result = [XML.Element]()
        while let child = stack.popLast() {
            guard SVGResourceBudget.spend() else { return [] }
            if child.name == "style" {
                result.append(child)
            } else {
                stack.append(contentsOf: child.children.reversed())
            }
        }
        return result
    }

    func parseStyleSheetElements(within element: XML.Element) -> [DOM.StyleSheet] {
        var sheets = [DOM.StyleSheet]()

        for e in findStyleElements(within: element) {
            // SwiftDraw fork change. SVG 2 §6.2 uses the HTML style processing model.
            // An absent or empty type selects CSS. Other languages must not affect the cascade.
            if let type = e.attributes["type"], !type.isEmpty, type.lowercased() != "text/css" { continue }
            if let media = e.attributes["media"], !isActive("media", condition: Self.removeCSSComments(from: media)) {
                continue
            }
            do {
                try sheets.append(parseStyleSheetElement(e.innerText, element: e, forLabels: element.containsLabels))
            } catch {
                Self.logParsingError(for: error, filename: filename, parsing: e)
            }
        }

        return sheets
    }

    // stop-color and stop-opacity through the cascade (attribute < rules < style="" < !important),
    // e.g. Illustrator's <stop class="st0"/> with .st0 { stop-color: … }.
    func cascadedStop(_ e: XML.Element) -> (color: DOM.Color?, opacity: DOM.Float?)? {
        let matched = styleContext.matcher?.match(e, using: self)
        guard matched != nil || e.attributes["style"].map(CustomProperties.usesVariables) == true else { return nil }
        let attributes = cascadedAttributes(e, matched: matched)
        // Both are non-inherited. Prevent raw stop attributes below an
        // invalid computed declaration from supplying the fallback.
        let color = attributes.stopColor ?? (attributes.resets.contains("stop-color") ? .keyword(.black) : nil)
        let opacity = attributes.stopOpacity ?? (attributes.resets.contains("stop-opacity") ? 1 : nil)
        return (color, opacity)
    }

    // presentation attributes through the cascade: attribute < rules < style="" < !important
    func cascadedAttributes(_ e: XML.Element, matched: DOM.StyleSheet.Matched? = nil) -> DOM.PresentationAttributes {
        let matched = matched ?? styleContext.matcher?.match(e, using: self)
        let style = parseStyleDeclarations(e)
        var attributes = (try? parsePresentationAttributes(e)) ?? DOM.PresentationAttributes()
        if let matched {
            attributes = attributes.applyingAttributes(matched.attributes)
        }
        attributes = attributes.applyingAttributes(style.normal)
        if let matched {
            attributes = attributes.applyingAttributes(matched.importantAttributes)
        }
        return attributes.applyingAttributes(style.important)
    }

    /// SVG 1.1 §13.2.4 / CSS Color 4: `stop-color="inherit"` takes the gradient's `stop-color`, and
    /// `currentColor` the `color` in effect on the <stop>, inherited from the gradient and its
    /// ancestors in the document (not from the element being painted).
    func resolveStopColor(
        _ stop: XML.Element,
        _ att: any AttributeParser,
        cascaded: DOM.Color?,
        gradient: XML.Element,
        ancestors: [XML.Element]
    ) -> DOM.Color {
        var color: DOM.Color? = try? att.parseFill("stop-color").getColor()
        if color == nil, Self.isInherit(att, "stop-color") {
            color = specifiedStopColor(gradient)
        }
        color = cascaded ?? color
        guard let color else { return .keyword(.black) }
        guard color == .currentColor else { return color }
        return currentColor(of: ancestors + [gradient, stop])
    }

    // the gradient's own stop-color; stop-color is not inherited, so this is the initial black when unset
    private func specifiedStopColor(_ gradient: XML.Element) -> DOM.Color? {
        let att = try? parseAttributes(gradient)
        let color = try? att?.parseFill("stop-color").getColor()
        return cascadedStop(gradient)?.color ?? color
    }

    /// The `color` in effect on the last element of `chain`, a path from the document root;
    /// `currentColor` (or an unreadable value) inherits, and the initial value is black.
    func currentColor(of chain: [XML.Element]) -> DOM.Color {
        var color = DOM.Color.keyword(.black)
        for e in chain {
            if let c = cascadedAttributes(e).color, c != .currentColor {
                color = c
            }
        }
        return color
    }

    static func isInherit(_ att: any AttributeParser, _ key: String) -> Bool {
        guard let raw: String = try? att.parseString(key) else { return false }
        return raw.trimmingCharacters(in: .whitespaces).lowercased() == "inherit"
    }

    // CSS Syntax Level 3 error recovery: a malformed rule or declaration is dropped on its own,
    // the rest of the sheet is kept.
    func parseStyleSheetElement(
        _ text: String?,
        element: XML.Element? = nil,
        forLabels: Bool = false
    ) throws -> DOM.StyleSheet {
        var sheet = DOM.StyleSheet()
        guard let text else { return sheet }
        let blocks = Self.parseCSSBlocks(text, isActive: isActive)

        for (prelude, declarations) in blocks.rules {
            try SVGResourceBudget.check()
            guard let selectors = DOM.StyleSheet.ComplexSelector.parseList(prelude) else { continue }
            let important = declarations.filter(\.important)
            let attributes = parsePresentationAttributes(
                important.isEmpty ? declarations : declarations.filter { !$0.important }
            )
            let importantAttributes =
                important.isEmpty ? DOM.PresentationAttributes() : parsePresentationAttributes(important)

            let labelDeclarations = forLabels ? Self.labelDeclarations(declarations) : []
            let variables = declarations.filter { $0.name.hasPrefix("--") }
            let geometry = declarations.filter { Self.geometryProperties.contains($0.name) }
            let animations = declarations.filter { SettledAnimations.isProperty($0.name) }
            let presentation = declarations.filter {
                !$0.name.hasPrefix("--") && !Self.geometryProperties.contains($0.name)
            }
            // Reparse a dynamic rule as a unit. This preserves source order
            // between literals, shorthand expansions and variable substitutions.
            let computed = presentation.contains { CustomProperties.usesVariables($0.value) } ? presentation : []
            for selector in selectors {
                // Each selector keeps its own copy of the parsed presentation attributes.
                try SVGResourceBudget.charge(.work, 512)
                var rule = DOM.StyleSheet.Rule(
                    selector: selector,
                    attributes: attributes,
                    importantAttributes: importantAttributes
                )
                rule.labelDeclarations = labelDeclarations
                rule.variables = variables
                rule.geometry = geometry
                rule.animations = animations
                rule.computed = computed
                sheet.rules.append(rule)
                if let simple = selector.simple {
                    sheet.attributes[simple] = (sheet.attributes[simple] ?? DOM.PresentationAttributes())
                        .applyingAttributes(attributes)
                        .applyingAttributes(importantAttributes)
                }
            }
        }

        sheet.keyframes = blocks.keyframes
        sheet.fonts = try blocks.fontFaces.compactMap { try parseFontFace($0, in: element) }
        return sheet
    }

    /// SwiftDraw fork change. The contents of any other conditional rule are left out.
    private func isActive(_ rule: String, condition: String) -> Bool {
        switch rule {
        case "media": DOM.StyleSheet.matchesMedia(condition, viewport: styleContext.viewport)
        case "supports": DOM.StyleSheet.supports(condition, parser: self)
        default: false
        }
    }

    /// With `.skipInvalidElements` an unusable `@font-face` is logged and dropped on its own,
    /// keeping the rest of the sheet. Otherwise it throws, like an invalid element.
    private func parseFontFace(
        _ entry: Result<[String: String], any Swift.Error>,
        in element: XML.Element?
    ) throws -> DOM.FontFace? {
        do {
            return try parseFontFace(entry.get())
        } catch {
            let error = InvalidFontFace(error: error)
            guard options.contains(.skipInvalidElements) else { throw error }
            Self.logParsingError(for: error, filename: filename, parsing: element)
            return nil
        }
    }

    struct InvalidFontFace: Swift.Error, CustomStringConvertible {
        var error: any Swift.Error
        var description: String { "invalid @font-face: \(error)" }
    }

    static func parseSelectorEntries(_ text: String?) throws -> [DOM.StyleSheet.Selector: [String: String]] {
        guard let text = text else { return [:] }
        var entries = [DOM.StyleSheet.Selector: [String: String]]()

        for (prelude, declarations) in parseCSSBlocks(text).rules {
            guard let selectors = DOM.StyleSheet.ComplexSelector.parseList(prelude) else { continue }
            for selector in selectors.compactMap(\.simple) {
                var copy = entries[selector] ?? [:]
                for d in declarations {
                    copy[d.name] = d.value
                }
                entries[selector] = copy
            }
        }

        return entries
    }

    /// The descriptors of each `@font-face`, or the error for a block that could not be read.
    static func parseFontFaceEntries(_ text: String?) throws -> [Result<[String: String], any Swift.Error>] {
        guard let text = text else { return [] }
        return parseCSSBlocks(text).fontFaces
    }

    struct CSSDeclaration: Equatable {
        var name: String
        var value: String
        var important: Bool
        // A syntactically valid var() wins the cascade before substitution.
        var computed = false
    }

    /// CSS Cascade 4 §7.3. A global keyword wins the cascade like any other value.
    enum CSSWideKeyword: String {
        case initial, inherit, unset, revert
        case revertLayer = "revert-layer"

        /// The inherited properties with their initial values
        private static let inherited = [
            "clip-rule": "nonzero", "color": "black", "color-interpolation": "sRGB", "direction": "ltr",
            "dominant-baseline": "auto", "fill": "black", "fill-opacity": "1", "fill-rule": "nonzero",
            "font": "medium serif", "font-family": "serif", "font-size": "medium", "font-style": "normal",
            "font-weight": "normal", "glyph-orientation-vertical": "auto", "letter-spacing": "normal",
            "marker": "none", "marker-end": "none", "marker-mid": "none", "marker-start": "none",
            "paint-order": "normal", "stroke": "none", "stroke-dasharray": "none", "stroke-dashoffset": "0",
            "stroke-linecap": "butt", "stroke-linejoin": "miter", "stroke-miterlimit": "4", "stroke-opacity": "1",
            "stroke-width": "1", "text-align": "start", "text-anchor": "start", "text-orientation": "mixed",
            "text-transform": "none", "visibility": "visible", "white-space": "normal", "word-spacing": "normal",
            "writing-mode": "horizontal-tb",
        ]

        /// A declaration without a value leaves the property unset, which inherits or takes the initial value,
        /// and hides every lower declaration. nil drops it: `inherit` on a property that is not inherited, and
        /// `revert-layer`, as cascade layers are not supported.
        func declaration(of property: String, important: Bool) -> CSSDeclaration? {
            let initial = Self.inherited[property]
            switch self {
            case .revertLayer: return nil
            case .inherit where initial == nil: return nil
            case .initial:
                guard let initial else { break }
                return CSSDeclaration(name: property, value: initial, important: important)
            case .inherit, .unset, .revert: break
            }
            return CSSDeclaration(name: property, value: "", important: important, computed: true)
        }
    }

    static func makeDictionary(_ declarations: [CSSDeclaration]) -> [String: String] {
        var dict = [String: String]()
        for d in declarations {
            dict[d.name] = d.value
        }
        return dict
    }

    /// The parts of a sheet that are read, each in source order
    struct CSSBlocks {
        var rules = [(prelude: String, declarations: [CSSDeclaration])]()
        // Its descriptors, or the error for a block that could not be read
        var fontFaces = [Result<[String: String], any Swift.Error>]()
        var keyframes = [DOM.StyleSheet.Keyframes]()
    }

    // Split a sheet into its blocks, including those inside a conditional rule that `isActive` accepts by its
    // name and condition. Other at-rules are skipped as complete blocks, and so is every one within a block.
    static func parseCSSBlocks(
        _ text: String,
        isWithinBlock: Bool = false,
        isActive: (_ rule: String, _ condition: String) -> Bool = {
            $0 == "media" && DOM.StyleSheet.matchesMedia($1)
        }
    ) -> CSSBlocks {
        // Scan slices of the original string. Turning a base64 @font-face into an array of Characters
        // before the font budget is checked would multiply its working set.
        guard SVGResourceBudget.spend(1 + text.utf8.count / 8) else { return CSSBlocks() }
        let css = removeCSSComments(from: text)
        var rest = css[...]
        var result = CSSBlocks()

        // Reads up to (not including) the first top-level character in stops, skipping strings, (), [].
        func scanPrelude(stops: Set<Character>) -> String {
            let start = rest.startIndex
            var depth = 0
            var quote: Character?
            while let c = rest.first {
                if c == "\\" {
                    // An escaped character is never a delimiter.
                    rest = rest.dropFirst(2)
                    continue
                } else if let q = quote {
                    // An unescaped newline ends a string (CSS Syntax §4.3.5, bad-string).
                    if c == q || c.isNewline { quote = nil }
                } else if c == "\"" || c == "'" {
                    quote = c
                } else if c == "(" || c == "[" {
                    depth += 1
                } else if c == ")" || c == "]" {
                    depth = max(0, depth - 1)
                } else if (depth == 0 || c == "{") && stops.contains(c) {
                    // A block always starts at '{', even after an unclosed '(' or '['.
                    break
                }
                rest = rest.dropFirst()
            }
            return String(css[start..<rest.startIndex])
        }

        // Reads a {} block, preserving its inner text and skipping the braces.
        func scanBlock() -> String {
            rest = rest.dropFirst()
            let start = rest.startIndex
            var depth = 1
            var quote: Character?
            while let c = rest.first {
                if c == "\\" {
                    rest = rest.dropFirst(2)
                    continue
                } else if let q = quote {
                    if c == q || c.isNewline { quote = nil }
                } else if c == "\"" || c == "'" {
                    quote = c
                } else if c == "{" {
                    depth += 1
                } else if c == "}" {
                    depth -= 1
                    if depth == 0 {
                        let end = rest.startIndex
                        rest = rest.dropFirst()
                        return String(css[start..<end])
                    }
                }
                rest = rest.dropFirst()
            }
            return String(css[start...])
        }

        while let c = rest.first {
            if c.isWhitespace || c == "}" || c == ";" {
                rest = rest.dropFirst()
                continue
            }
            // HTML comment markers are allowed at the top level of a sheet.
            if rest.hasPrefix("<!--") {
                rest = rest.dropFirst(4)
                continue
            }
            if rest.hasPrefix("-->") {
                rest = rest.dropFirst(3)
                continue
            }
            guard SVGResourceBudget.spend(128) else { return CSSBlocks() }
            if c == "@" {
                let prelude = scanPrelude(stops: ["{", ";"])
                guard rest.first == "{" else {
                    rest = rest.dropFirst()
                    continue
                }
                let name = prelude.dropFirst().prefix { !$0.isWhitespace && $0 != "(" }.lowercased()
                let condition = String(prelude.dropFirst(1 + name.count))
                switch name {
                case _ where isWithinBlock: _ = scanBlock()
                case "font-face":
                    result.fontFaces.append(parseFontFaceDescriptors(prelude: prelude, block: scanBlock()))
                case "keyframes", "-webkit-keyframes":
                    let name = condition.trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    let rules = parseCSSBlocks(scanBlock(), isWithinBlock: true).rules
                    result.keyframes.append(DOM.StyleSheet.Keyframes(name: name, rules: rules))
                case _ where isActive(name, condition):
                    // Consume the opening brace alone. The main loop already skips
                    // closing braces, so active nested rules need no recursive scan.
                    rest = rest.dropFirst()
                default: _ = scanBlock()
                }
                continue
            }

            let prelude = scanPrelude(stops: ["{"])
            guard !rest.isEmpty else { break }
            let block = scanBlock()
            result.rules.append((prelude.trimmingCharacters(in: .whitespacesAndNewlines), parseCSSDeclarations(block)))
        }

        return result
    }

    // A garbled `@font-face` (or one with a prelude) fails by itself, without failing the rules after it.
    static func parseFontFaceDescriptors(prelude: String, block: String) -> Result<[String: String], any Swift.Error> {
        guard prelude.dropFirst("@font-face".count).allSatisfy(\.isWhitespace) else {
            return .failure(XMLParser.Error.invalid)
        }
        var descriptors = XMLParser.Scanner(text: block + "}")
        return Result { try descriptors.scanAtttributes(fontFace: true) }
    }

    static func hasBadString(_ text: String) -> Bool {
        var quote: Character?
        var escaped = false
        for c in text {
            if escaped {
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else if let q = quote {
                if c == q { quote = nil }
                if c.isNewline { return true }
            } else if c == "\"" || c == "'" {
                quote = c
            }
        }
        // a string still open at the end of the value is closed by EOF, not bad
        return false
    }

    // A declaration without a name or a value is skipped; the others are kept (CSS Syntax §5.4.5).
    static func parseCSSDeclarations(_ text: String) -> [CSSDeclaration] {
        DOM.StyleSheet.ComplexSelector.splitTopLevel(text, separator: ";").compactMap { declaration in
            guard let colon = declaration.firstIndex(of: ":") else { return nil }
            let name = declaration[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            var value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            // a nested block (CSS nesting) is not a declaration
            guard !name.isEmpty, !name.contains("{"), !name.contains("}") else { return nil }

            // a string cut by a newline makes the declaration invalid
            guard !Self.hasBadString(String(declaration[declaration.index(after: colon)...])) else { return nil }

            let stripped = XMLParser.Attributes.removingImportant(from: value)
            let important = stripped != value
            value = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            // Empty custom properties are defined. Only the initial guaranteed-invalid
            // value (or an invalid reference) selects the consumer's fallback.
            if name.hasPrefix("--") { return CSSDeclaration(name: name, value: value, important: important) }
            guard !value.isEmpty else { return nil }
            // SwiftDraw fork change. These properties read their own global keywords.
            let property = name.lowercased()
            let keyword = value.lowercased()
            if (keyword == "inherit" && property == "overflow")
                || (property == "line-height" && ["initial", "inherit", "unset"].contains(keyword))
            {
                value = keyword
            } else if property != "shape-rendering", let keyword = CSSWideKeyword(rawValue: keyword) {
                return keyword.declaration(of: property, important: important)
            }
            return CSSDeclaration(name: property, value: CSSMath.simplify(value), important: important)
        }
    }

    static func removeCSSComments(from text: String) -> String {
        guard text.contains("/*") else { return text }
        // Keep quoted contents and never join distinct tokens across a comment.
        var rest = text[...]
        var start = rest.startIndex
        var quote: Character?
        var result = ""
        while let c = rest.first {
            if c == "\\" {
                rest = rest.dropFirst(2)
                continue
            }
            if let marker = quote {
                if c == marker || c.isNewline { quote = nil }
            } else if c == "'" || c == "\"" {
                quote = c
            } else if c == "/", rest.hasPrefix("/*") {
                result.append(contentsOf: text[start..<rest.startIndex])
                rest = rest.dropFirst(2)
                while !rest.isEmpty && !rest.hasPrefix("*/") { rest = rest.dropFirst() }
                rest = rest.dropFirst(2)
                start = rest.startIndex
                if CustomProperties.needsSeparator(after: result.utf8.last, before: rest.utf8.first) {
                    result.append(" ")
                }
                continue
            }
            rest = rest.dropFirst()
        }
        result.append(contentsOf: text[start...])
        return result
    }
}

extension XMLParser.Scanner {

    enum BlockDeclaration {
        case selector([DOM.StyleSheet.Selector])
        case atRule(String)
        case fontFace(Result<[String: String], any Swift.Error>)
    }

    mutating func scanNextBlockDecl() throws -> (BlockDeclaration, [String: String])? {
        if let descriptors = scanNextFontFace() {
            return (.fontFace(descriptors), [:])
        }
        if let name = scanUnknownAtRule() {
            return (.atRule(name), [:])
        }
        let selectorTypes = try scanSelectorTypes()
        guard !selectorTypes.isEmpty else { return nil }
        return (.selector(selectorTypes), try scanAtttributes())
    }

    private mutating func scanNextClass() throws -> String? {
        guard doScanString(".") else { return nil }
        return try scanSelectorName()
    }

    private mutating func scanNextID() throws -> String? {
        guard doScanString("#") else { return nil }
        return try scanSelectorName()
    }

    /// Consumes a whole `@font-face` rule. Its descriptors are read from the block alone,
    /// so a garbled block fails by itself without consuming or failing the rules after it.
    mutating func scanNextFontFace() -> Result<[String: String], any Swift.Error>? {
        guard doScanString("@font-face") else {
            return nil
        }
        let prelude = (try? scanString(upTo: .init(charactersIn: "{"))) ?? ""
        guard let block = scanBlock(), prelude.isEmpty else {
            return .failure(XMLParser.Error.invalid)
        }
        var descriptors = XMLParser.Scanner(text: block + "}")
        return Result { try descriptors.scanAtttributes(fontFace: true) }
    }

    /// Consumes a `{ … }` block, including nested braces and quoted strings, and returns its contents
    /// without the outer braces. A block left open runs to the end of the text.
    mutating func scanBlock() -> String? {
        guard doScanString("{") else { return nil }
        let text = scanner.string
        let start = currentIndex
        var index = start
        var depth = 1
        var quote: Character?
        while index < text.endIndex {
            let character = text[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    currentIndex = text.index(after: index)
                    scanner.currentIndex = currentIndex
                    return String(text[start..<index])
                }
            }
            index = text.index(after: index)
        }
        currentIndex = text.endIndex
        scanner.currentIndex = currentIndex
        return String(text[start...])
    }

    /// Skips unknown @ rules (e.g. @media, @supports) including nested blocks.
    /// Returns the rule name if an unknown @ rule was consumed, nil otherwise.
    mutating func scanUnknownAtRule() -> String? {
        guard doScanString("@") else { return nil }
        guard let name = try? scanString(upTo: .init(charactersIn: "{")),
            doScanString("{")
        else { return nil }
        var depth = 1
        while depth > 0 && !isEOF {
            if doScanString("{") {
                depth += 1
            } else if doScanString("}") {
                depth -= 1
            } else {
                _ = try? scanString(upTo: .init(charactersIn: "{}"))
            }
        }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private mutating func scanNextElement() throws -> String? {
        do {
            return try scanSelectorName()
        } catch {
            guard isEOF else {
                throw error
            }
            return nil
        }
    }

    private mutating func scanSelectorName() throws -> String? {
        guard !nextScanString("{") else { return nil }
        let name = try scanString(upTo: .init(charactersIn: "{,")).trimmingCharacters(in: .whitespacesAndNewlines)
        scanStringIfPossible(",")
        return name
    }

    mutating func scanSelectorTypes() throws -> [DOM.StyleSheet.Selector] {
        var selectors: [DOM.StyleSheet.Selector] = []
        while let next = try scanNextSelectorType() {
            selectors.append(next)
        }
        return selectors
    }

    private mutating func scanNextSelectorType() throws -> DOM.StyleSheet.Selector? {
        if let name = try scanNextClass() {
            return .class(name)
        } else if let name = try scanNextID() {
            return .id(name)
        } else if let name = try scanNextElement() {
            return .element(name)
        } else {
            return nil
        }
    }

    mutating func scanAtttributes(fontFace: Bool = false) throws -> [String: String] {
        _ = doScanString("{")
        var attributes = [String: String]()
        var last: String?
        repeat {
            last = try scanNextAttributeKey()
            if let last = last {
                // SwiftDraw fork change. Range lists can span lines. Keep the preceding
                // valid descriptor when a later declaration is empty or malformed.
                if fontFace, last.utf8.count == 13, last.lowercased() == "unicode-range" {
                    try SVGResourceBudget.charge(.work, 64)
                    let value = try? scanString(
                        upTo: .init(charactersIn: ";}"),
                        preservingStrings: true,
                        skippingWhitespace: false
                    )
                    _ = doScanString(";")
                    if let value, attributes["unicode-range"] == nil || DOM.FontFace.UnicodeRange(value) != nil {
                        attributes["unicode-range"] = value
                    }
                } else {
                    attributes[last] = try scanNextAttributeValue()
                }
            }
        } while last != nil
        return attributes
    }

    mutating func scanNextAttribute() throws -> (key: String, value: String)? {
        if let key = try scanNextAttributeKey() {
            return (key: key, value: try scanNextAttributeValue())
        }
        return nil
    }

    mutating func scanNextAttributeKey() throws -> String? {
        guard !doScanString("}") else { return nil }
        let key = try scanString(upTo: ":")
        _ = try scanString(":")
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    mutating func scanNextAttributeValue() throws -> String {
        let value = try scanString(upTo: .init(charactersIn: ";\n}"), preservingStrings: true)
        _ = doScanString(";")
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension String {
    var unquoted: String {
        if (hasPrefix("'") && hasSuffix("'")) || (hasPrefix("\"") && hasSuffix("\"")) {
            return String(dropFirst().dropLast())
        }
        return self
    }
}
//Allow Dictionary to become an attribute parser
extension Dictionary: AttributeParser where Key == String, Value == String {
    package var parser: any AttributeValueParser { return XMLParser.ValueParser() }
    package var options: XMLParser.Options { return [] }

    package func parse<T>(_ key: String, _ exp: (String) throws -> T) throws -> T {
        guard let value = self[key] else {
            throw XMLParser.Error.missingAttribute(name: key)
        }
        // SwiftDraw fork change. SVG 2 §6.6 treats a presentation attribute as a CSS value.
        // Priority is invalid here. The declaration parser already separated valid CSS priorities.
        if value.contains("!"), XMLParser.Attributes.removingImportant(from: value) != value {
            throw XMLParser.Error.invalidAttribute(name: key, value: value)
        }
        return try exp(value)
    }
}
