//
//  Parser.XML.Element.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 31/12/16.
//  Copyright 2020 Simon Whitty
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

extension XMLParser {

    /// A geometry value with a default (a position, a corner radius, an image size): a missing or invalid value
    /// leaves it unset so the default applies, rather than invalidating the element.
    /// Sizes without a usable default (`width`, `height`, `r`) are still required.
    /// Units, percentages and `em`/`ex` resolve as in `resolveLength(_:_:)`.
    func parseDefaultedLength(
        _ att: any AttributeParser,
        _ key: String,
        _ direction: LengthDirection
    ) -> DOM.Coordinate? {
        try? parseLength(att, key, direction) as DOM.Coordinate?
    }

    func parseLine(_ att: any AttributeParser) throws -> DOM.Line {
        // x1, y1, x2 and y2 default to 0
        DOM.Line(
            x1: parseDefaultedLength(att, "x1", .horizontal) ?? 0,
            y1: parseDefaultedLength(att, "y1", .vertical) ?? 0,
            x2: parseDefaultedLength(att, "x2", .horizontal) ?? 0,
            y2: parseDefaultedLength(att, "y2", .vertical) ?? 0
        )
    }

    /// A non-negative length; a negative value is an error (SVG 2 §10.2, §10.3, §10.4).
    func parseNonNegativeLength(
        _ att: any AttributeParser,
        _ key: String,
        _ direction: LengthDirection
    ) throws -> DOM.Coordinate {
        let length: DOM.Coordinate = try parseLength(att, key, direction)
        guard length >= 0 else { throw XMLParser.Error.invalid }
        return length
    }

    /// An `rx`/`ry` that may be `auto` (SVG 2 §10.3, §10.4): missing, invalid or negative values are `nil`.
    func parseAutoRadius(_ att: any AttributeParser, _ key: String, _ direction: LengthDirection) -> DOM.Coordinate? {
        guard let radius = parseDefaultedLength(att, key, direction), radius >= 0 else { return nil }
        return radius
    }

    func parseCircle(_ att: any AttributeParser) throws -> DOM.Circle {
        let r = try parseNonNegativeLength(att, "r", .other)
        return DOM.Circle(
            cx: parseDefaultedLength(att, "cx", .horizontal),
            cy: parseDefaultedLength(att, "cy", .vertical),
            r: r
        )
    }

    func parseEllipse(_ att: any AttributeParser) throws -> DOM.Ellipse {
        // SVG 2: an auto rx uses ry and vice versa; both auto is 0, which disables rendering
        let rx = parseAutoRadius(att, "rx", .horizontal)
        let ry = parseAutoRadius(att, "ry", .vertical)
        return DOM.Ellipse(
            cx: parseDefaultedLength(att, "cx", .horizontal),
            cy: parseDefaultedLength(att, "cy", .vertical),
            rx: rx ?? ry ?? 0,
            ry: ry ?? rx ?? 0
        )
    }

    func parseRect(_ att: any AttributeParser) throws -> DOM.Rect {
        let width = try parseNonNegativeLength(att, "width", .horizontal)
        let height = try parseNonNegativeLength(att, "height", .vertical)
        let rect = DOM.Rect(width: width, height: height)

        rect.x = parseDefaultedLength(att, "x", .horizontal)
        rect.y = parseDefaultedLength(att, "y", .vertical)
        rect.rx = parseAutoRadius(att, "rx", .horizontal)
        rect.ry = parseAutoRadius(att, "ry", .vertical)

        return rect
    }

    func parsePolyline(_ att: any AttributeParser) throws -> DOM.Polyline {
        return DOM.Polyline(points: try att.parsePoints("points"))
    }

    func parsePolygon(_ att: any AttributeParser) throws -> DOM.Polygon {
        return DOM.Polygon(points: try att.parsePoints("points"))
    }

    // SwiftDraw fork change. A nested SVG or symbol parses a new viewport before
    // registering its ID. Keep its cascaded values off the caller's stack while
    // parsing children. Ordinary graphics apply them directly without a closure.
    private struct GraphicsStyle {
        let attributes: DOM.PresentationAttributes
        let style: (normal: DOM.PresentationAttributes, important: DOM.PresentationAttributes)
        let matched: DOM.StyleSheet.Matched?

        func apply(to element: DOM.GraphicsElement) {
            element.attributes = attributes
            element.style = style.normal
            element.importantStyle = style.important
            element.matchedStyle = matched
        }
    }

    private func graphicsStyle(_ e: XML.Element, _ att: Attributes) throws -> GraphicsStyle {
        let attributes = try parsePresentationAttributes(e, resolved: att.element)
        let style = parseStyleDeclarations(e)
        let matched = styleContext.matcher?.match(e, using: self)
        // `em` and `ex` lengths of this element (and font-size inherited by its children)
        lengthContext.font = fontMetrics(
            attributes: attributes,
            style: style,
            matched: matched,
            inheriting: lengthContext.font
        )
        return GraphicsStyle(attributes: attributes, style: style, matched: matched)
    }

    private func viewportStyle(_ e: XML.Element, _ att: Attributes) throws -> (DOM.GraphicsElement) -> Void {
        try graphicsStyle(e, att).apply
    }

    func parseGraphicsElement(_ e: XML.Element) throws -> DOM.GraphicsElement? {
        let att = try parseAttributes(e)
        if e.name == "svg" || e.name == "symbol" {
            let apply = try viewportStyle(e, att)
            let ge: DOM.GraphicsElement = e.name == "svg" ? try parseSVG(e) : try parseSymbol(e, att)
            try finishElement(ge, e, att)
            apply(ge)
            return ge
        }
        return try parseOrdinaryElement(e, att)
    }

    private func parseOrdinaryElement(_ e: XML.Element, _ att: Attributes) throws -> DOM.GraphicsElement? {
        // SwiftDraw fork change. CSS inherits `white-space`, but browsers start every `text` from collapsed white space.
        // Illustrator preserves it on the root, where authors never see it take effect.
        if e.name == "text" { lengthContext.font.whiteSpace = .collapse }
        let style = try graphicsStyle(e, att)
        let ge: DOM.GraphicsElement
        switch e.name {
        case "g": ge = try parseGroup(e)
        case "line": ge = try parseLine(att)
        case "circle": ge = try parseCircle(att)
        case "ellipse": ge = try parseEllipse(att)
        case "rect": ge = try parseRect(att)
        case "polyline": ge = try parsePolyline(att)
        case "polygon": ge = try parsePolygon(att)
        case "path": ge = try parsePath(att)
        case "text":
            guard let text = try parseText(att, element: e) else { return nil }
            ge = text
        case "a":
            guard let anchor = try parseAnchor(att, element: e) else { return nil }
            ge = anchor
        case "use": ge = try parseUse(att)
        case "switch": ge = try parseSwitch(e)
        case "image": ge = try parseImage(att)
        case "foreignObject": ge = try parseForeignObject(e, att)
        case "title", "desc", "metadata", "defs", "style", "clipPath", "mask", "marker", "filter", "pattern",
            "linearGradient", "radialGradient", "view":
            return nil
        default:
            LogSink.diagnostics?(
                .unsupportedElement(name: e.name, line: e.parsedLocation?.line, column: e.parsedLocation?.column)
            )
            return nil
        }

        try finishElement(ge, e, att)
        style.apply(to: ge)
        return ge
    }

    private func finishElement(_ ge: DOM.GraphicsElement, _ e: XML.Element, _ att: Attributes) throws {
        let elementAtt = try parseElementAttributes(att)
        ge.id = elementAtt.id
        ge.class = elementAtt.class
        if let value = e.attributes["pathLength"] {
            switch e.name {
            case "path", "line", "circle", "ellipse", "rect", "polygon", "polyline":
                ge.pathLength = Self.parseNonnegativeNumber(value)
            default:
                break
            }
        }
        parseConditionalAttributes(att, into: ge)

        if let id = ge.id, referenceContext.firstWithID[id] === e,
            referenceContext.elements[id] == nil
        {
            referenceContext.elements[id] = ge
        }
    }

    func parseGraphicsElements(_ elements: [XML.Element]) throws -> [DOM.GraphicsElement] {
        var result = [DOM.GraphicsElement]()
        // Preserve both computed font size and line height across siblings.
        let font = lengthContext.font
        defer { lengthContext.font = font }
        var stack: [(XML.Element, parent: (any ContainerElement)?, font: DOM.FontMetrics)] =
            elements
            .reversed()
            .map { ($0, parent: nil, font: font) }

        while let (element, parent, inheritedFont) = stack.popLast() {
            // SwiftDraw fork change. A tolerant attribute parser may already have exceeded a budget.
            try SVGResourceBudget.check()
            lengthContext.font = inheritedFont

            // not routed through skippingInvalid(_:_:): nested <svg> recurses through here and
            // the extra generic/closure frames overflow the small stacks of test threads
            let ge: DOM.GraphicsElement
            do {
                guard let parsed = try parseGraphicsElement(element) else { continue }
                ge = parsed
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if let parseError = parseError(for: error, parsing: element, with: options) {
                    throw parseError
                }
                continue
            }

            if var parent {
                parent.childElements.append(ge)
            } else {
                result.append(ge)
            }

            // a nested <svg> has already parsed its own children (with its own defs and styles),
            // and a <symbol> in its own viewport
            if let container = ge as? any ContainerElement, !(ge is DOM.SVG), !(ge is DOM.Symbol) {
                let font = lengthContext.font
                stack.append(contentsOf: element.children.reversed().map { ($0, container, font) })
            }

        }

        return result
    }

    /// Appends `parse(element)` to `array`; with `.skipInvalidElements` an error drops the element instead of throwing.
    /// Kept out of line: the recursive `parse…s(_:)` walkers call it so their own frames stay small
    /// (500 nested groups must still fit the small stacks of test threads).
    @inline(never)
    func appendSkippingInvalid<T>(_ array: inout [T], _ element: XML.Element, _ parse: (XML.Element) throws -> T) throws
    {
        do {
            array.append(try parse(element))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if let parseError = parseError(for: error, parsing: element, with: options) {
                throw parseError
            }
        }
    }

    func parseError(for error: any Swift.Error, parsing element: XML.Element, with options: Options) -> XMLParser.Error?
    {
        guard options.contains(.skipInvalidElements) == false else {
            Self.logParsingError(for: error, filename: filename, parsing: element)
            return nil
        }

        switch error {
        case let XMLParser.Error.invalidElement(name, error, line, column):
            return .invalidElement(
                name: name,
                error: error,
                line: line,
                column: column
            )
        default:
            return .invalidElement(
                name: element.name,
                error: error,
                line: element.parsedLocation?.line,
                column: element.parsedLocation?.column
            )
        }
    }

    func parseGroup(_ e: XML.Element) throws -> DOM.Group {
        guard e.name == "g" else {
            throw Error.invalid
        }

        return DOM.Group()
    }

    func parseSwitch(_ e: XML.Element) throws -> DOM.Switch {
        guard e.name == "switch" else {
            throw Error.invalid
        }

        return DOM.Switch()
    }

    func parseAttributes(_ e: XML.Element) throws -> Attributes {
        var element = presentationValues(of: e)
        var style = [String: String]()
        if let text = element["style"] {
            element["style"] = nil
            style = try parseStyleAttributes(text)
        }
        applyGeometry(of: e, to: &style)
        if !style.isEmpty { substitutePresentationValues(in: &style, for: e) }
        return Attributes(parser: ValueParser(), options: options, element: element, style: style)
    }

    /// SVG 1.1 §11.4: `none` or a list of non-negative lengths / percentages; returns nil when invalid.
    static func parseDashArray(_ text: String) -> [DOM.DashLength]? {
        guard SVGResourceBudget.spend(1 + text.utf8.count / 16) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "none" {
            return []
        }
        func isSeparator(_ c: Character) -> Bool {
            c == "," || c == " " || c == "\t" || c == "\n" || c == "\r"
        }
        return try? parseList(trimmed, separating: isSeparator) { token in
            guard let length = parseDashLength(token), !length.isNegative else { throw Error.invalid }
            return length
        }
    }

    // SwiftDraw fork change. Share one bounded scanner for dash lengths and text
    // positioning lists. Charge before turning each slice into a standalone string.
    static func parseList<T>(
        _ value: String,
        separating isSeparator: (Character) -> Bool = { $0 == "," || $0.isWhitespace },
        transform: (String) throws -> T
    ) throws -> [T] {
        var result = [T]()
        var rest = value[...]
        while !rest.isEmpty {
            rest = rest.drop(while: isSeparator)
            if rest.isEmpty { break }
            try SVGResourceBudget.charge(.work, 8)
            let end = rest.firstIndex(where: isSeparator) ?? rest.endIndex
            result.append(try transform(String(rest[..<end])))
            rest = rest[end...]
        }
        guard !result.isEmpty else { throw XMLParser.Error.invalid }
        return result
    }

    /// `letter-spacing` and `word-spacing`: `normal` (0) or a length; `em` and `%` are of the font-size
    static func parseSpacing(_ text: String) -> DOM.DashLength? {
        let text = XMLParser.Attributes.removingImportant(from: text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.lowercased() != "normal" else { return .absolute(0) }
        return parseDashLength(text)
    }

    /// Only stylesheet and inline declarations participate. SVG 2 does not
    /// define line-height as a presentation attribute.
    static func parseLineHeight(_ text: String) -> DOM.Label.LineHeight? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "normal", "initial": return .normal
        case "inherit", "unset": return .inherit
        default:
            if let scale = parseNonnegativeNumber(value) { return .multiplier(scale) }
            if value.hasSuffix("%") {
                guard let amount = parseNonnegativeNumber(String(value.dropLast())) else { return nil }
                return .length(.percentage(amount))
            }
            guard let length = parseDashLength(value), !length.isNegative else { return nil }
            return .length(length)
        }
    }

    static func parseDashLength(_ text: String) -> DOM.DashLength? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("%") {
            guard let value = Float(text.dropLast()), value.isFinite else { return nil }
            return .percentage(value)
        }
        var scanner = XMLParser.Scanner(text: text)
        scanner.scanner.charactersToBeSkipped = nil
        guard let number = try? scanner.scanDouble(), number.isFinite else { return nil }
        let length: DOM.DashLength
        switch scanner.scanUnit() {
        case .em: length = .em(Float(number))
        case .ex: length = .document(.init(value: Float(number), unit: .ex))
        case let unit?:
            let pixels = Float(number.apply(unit: unit))
            guard pixels.isFinite else { return nil }
            length = .absolute(pixels)
        case nil:
            if let unit = scanner.scanDocumentUnit() {
                length = .document(.init(value: Float(number), unit: unit))
            } else {
                length = .absolute(Float(number))
            }
        }
        return scanner.isEOF ? length : nil
    }

    func parsePresentationAttributes(
        _ e: XML.Element,
        resolved: [String: String]? = nil
    ) throws -> DOM.PresentationAttributes {
        var result = try parsePresentationAttributes(resolved ?? presentationValues(of: e))
        result.language = Self.language(in: e.attributes)
        result.whiteSpace = result.whiteSpace ?? Self.xmlSpace(in: e.attributes)
        return result
    }

    /// SVG 2 §5.11.3. Read the XML attribute before the unqualified one, including
    /// an explicit empty value. Accept bounded BCP 47 subtags, leaving language
    /// matching and localized glyph selection to the platform.
    static func language(in attributes: [String: String]) -> String? {
        guard let value = attributes["xml:lang"] ?? attributes["lang"] else { return nil }
        guard !value.isEmpty, value.utf8.count <= 255 else { return "" }
        let parts = value.utf8.split(separator: UInt8(ascii: "-"), omittingEmptySubsequences: false)
        func letter(_ byte: UInt8) -> Bool {
            (65...90).contains(byte) || (97...122).contains(byte)
        }
        guard let first = parts.first, first.allSatisfy(letter),
            parts.allSatisfy({ part in
                (1...8).contains(part.count) && part.allSatisfy { letter($0) || (48...57).contains($0) }
            })
        else { return "" }
        return value
    }

    // style="" in source order: the last valid declaration of a property wins,
    // `!important` ones are kept apart so they can override `!important` stylesheet rules
    func parseStyleDeclarations(
        _ e: XML.Element,
        fontOnly: Bool = false
    ) -> (normal: DOM.PresentationAttributes, important: DOM.PresentationAttributes) {
        func isNeeded(_ declaration: CSSDeclaration) -> Bool {
            switch declaration.name {
            case "font", "font-size", "font-family", "font-weight", "font-style", "line-height",
                "writing-mode", "text-orientation", "glyph-orientation-vertical":
                true
            default: !fontOnly
            }
        }
        var declarations = [CSSDeclaration]()
        if let styleText = e.attributes["style"] {
            declarations = Self.parseCSSDeclarations(Self.removeCSSComments(from: styleText)).filter(isNeeded)
            if let matcher = styleContext.matcher, CustomProperties.usesVariables(styleText) {
                declarations = matcher.substitute(declarations, for: e)
            }
        }
        // SwiftDraw fork change. Normal declarations after the authored ones have the priority of an animation.
        if let settled = styleContext.matcher?.settledStyle(of: e) {
            declarations += settled.filter(isNeeded)
        }
        guard !declarations.isEmpty else { return (.init(), .init()) }
        return presentationStyle(declarations)
    }

    func presentationStyle(
        _ declarations: [CSSDeclaration]
    )
        -> (normal: DOM.PresentationAttributes, important: DOM.PresentationAttributes)
    {
        let important = declarations.filter(\.important)
        // most style attributes have no !important: skip a second parse of an empty partition
        guard !important.isEmpty else {
            return (parsePresentationAttributes(declarations), DOM.PresentationAttributes())
        }
        return (
            parsePresentationAttributes(declarations.filter { !$0.important }),
            parsePresentationAttributes(important)
        )
    }

    // Parse a dictionary once and validate repeated properties in source order.
    // A parse-time error (e.g. fill:bleu) keeps the earlier valid declaration.
    // A valid var() can only fail later, after the cascade has selected it.
    func parsePresentationAttributes(_ declarations: [CSSDeclaration]) -> DOM.PresentationAttributes {
        let expanded = Self.expandingShorthands(declarations, includingLineHeight: true)
        let (effective, computed) = Self.afterSubstitution(expanded)
        var result = parsedPresentationStyle(effective)
        if !computed.isEmpty { result.resetInvalidProperties(computed, using: result) }
        return result
    }

    // Discard lower declarations only where a later var() won, preserving
    // any literal overrides after it. The caller also needs the affected names
    // to mask lower rules and XML hints when the result has the wrong type.
    static func afterSubstitution(_ expanded: [CSSDeclaration]) -> ([CSSDeclaration], Set<String>) {
        guard expanded.contains(where: \.computed) else { return (expanded, []) }
        var computed = Set<String>()
        var effective = [CSSDeclaration]()
        for declaration in expanded.reversed() {
            let name = declaration.name == "background" ? "background-color" : declaration.name
            guard !computed.contains(name) else { continue }
            if declaration.computed { computed.insert(name) }
            if !declaration.value.isEmpty { effective.append(declaration) }
        }
        return (effective.reversed(), computed)
    }

    private func parsedPresentationStyle(_ declarations: [CSSDeclaration]) -> DOM.PresentationAttributes {
        var counts = [String: Int]()
        for d in declarations {
            counts[d.name, default: 0] += 1
        }
        var unique = [String: String]()
        for d in declarations where counts[d.name] == 1 {
            unique[d.name] = d.value
        }
        var result = (try? parsePresentationAttributes(unique)) ?? DOM.PresentationAttributes()
        for d in declarations where counts[d.name, default: 0] > 1 {
            if let att = try? parsePresentationAttributes([d.name: d.value]) {
                result = result.applyingAttributes(att)
            }
        }
        // SwiftDraw fork change. CSS-only declarations do not double as SVG presentation attributes.
        // Resolve the solid-color shorthand and longhand together in authored order.
        for declaration in declarations {
            switch declaration.name {
            case "line-height":
                if let height = Self.parseLineHeight(declaration.value) { result.lineHeight = height }
            case "mix-blend-mode":
                if let mode = DOM.MixBlendMode(css: declaration.value) { result.mixBlendMode = mode }
            case "text-transform":
                if let transform = DOM.TextTransform(css: declaration.value) { result.textTransform = transform }
            case "isolation":
                switch declaration.value.lowercased() {
                case "isolate": result.isolation = true
                case "auto", "initial", "unset": result.isolation = false
                default: break
                }
            case "background", "background-color":
                if let color = try? parseFill(declaration.value).getColor() {
                    result.backgroundColor = color
                }
            default: continue
            }
        }
        return result
    }

    /// The `marker` shorthand sets `marker-start`, `marker-mid` and `marker-end` (SVG 2 §11.6.4), and
    /// `font` sets `font-style`, `font-weight`, `font-size` and `font-family` (CSS Fonts 4 §2.8).
    /// They are CSS properties only, not presentation attributes (SVG 2 §6.6); expanded in place so a
    /// later longhand still overrides them, and an earlier one is overridden. An invalid `font` is dropped.
    static func expandingShorthands(
        _ declarations: [CSSDeclaration],
        includingLineHeight: Bool = false
    ) -> [CSSDeclaration] {
        guard
            declarations.contains(where: {
                $0.name == "marker" || $0.name == "font" || $0.name == "text-decoration"
                    || $0.name == "glyph-orientation-vertical"
            })
        else { return declarations }
        return declarations.flatMap { d -> [CSSDeclaration] in
            func longhand(_ name: String, _ value: String) -> CSSDeclaration {
                CSSDeclaration(name: name, value: value, important: d.important, computed: d.computed)
            }
            switch d.name {
            case "glyph-orientation-vertical":
                let value = DOM.TextOrientation(legacy: d.value)?.rawValue
                guard value != nil || d.computed else { return [] }
                return [longhand("text-orientation", value ?? "")]
            case "text-decoration":
                return [longhand("text-decoration-line", d.value)]
            case "marker":
                return ["marker-start", "marker-mid", "marker-end"].map { longhand($0, d.value) }
            case "font":
                let value = XMLParser.Attributes.removingImportant(from: d.value)
                if let font = parseFontShorthand(value, includingLineHeight: includingLineHeight) {
                    return font.map { longhand($0.name, $0.value) }
                }
                guard d.computed else { return [] }
                var names = ["font-style", "font-weight", "font-size", "font-family"]
                if includingLineHeight { names.append("line-height") }
                return names.map { longhand($0, "") }
            default:
                return [d]
            }
        }
    }

    // inline style and the stylesheet rules matched against the document tree
    func applyStyle(of e: XML.Element, to element: DOM.GraphicsElement) {
        let style = parseStyleDeclarations(e)
        element.style = style.normal
        element.importantStyle = style.important
        element.matchedStyle = styleContext.matcher?.match(e, using: self)
    }

    // A malformed declaration (`fill:`, `fill`, empty) is skipped; the others are kept.
    func parseStyleAttributes(_ data: String) throws -> [String: String] {
        var style = [String: String]()

        // Count the scan even for whitespace, comments or an invalid declaration.
        try SVGResourceBudget.charge(.work, 16 + data.utf8.count / 16)
        let data = Self.removeCSSComments(from: data)
        let complete = DOM.StyleSheet.ComplexSelector.forEachTopLevel(
            data,
            separator: ";",
            separatorWork: 16
        ) { declaration in
            guard let colon = declaration.firstIndex(of: ":") else { return }
            let key = declaration[declaration.startIndex..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { return }
            style[key] = value
        }
        if !complete { try SVGResourceBudget.check() }
        return style
    }

    // An invalid value drops the attribute (the spec default applies) rather than the document.
    private func lenient<T>(_ parse: () throws -> T?) -> T? {
        (try? parse()) ?? nil
    }

    // opacity outside 0...1 is clamped; an invalid value (`0.1mm`, `x`) is dropped
    private func opacity(_ att: any AttributeParser, _ key: String) -> DOM.Float? {
        lenient { try att.parseString(key) as String? }.flatMap(Self.parseOpacity)
    }

    /// `<number> | <percentage>` clamped to 0...1 (CSS Color 4 §11.1); nil when invalid.
    static func parseOpacity(_ text: String) -> DOM.Float? {
        let text = XMLParser.Attributes.removingImportant(from: text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let isPercentage = text.hasSuffix("%")
        guard let number = Double(isPercentage ? String(text.dropLast()) : text), number.isFinite else {
            return nil
        }
        let value = isPercentage ? number / 100 : number
        return DOM.Float(min(max(value, 0), 1))
    }

    static func isNone(_ value: String) -> Bool {
        XMLParser.Attributes.removingImportant(from: value)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() == "none"
    }

    // `none` is kept as DOM.noneURL so it overrides a reference from a lower rule
    private func urlOrNone(_ att: any AttributeParser, _ key: String) -> DOM.URL? {
        if let raw = lenient({ try att.parseString(key) as String? }), Self.isNone(raw) {
            return DOM.noneURL
        }
        return lenient { try att.parseUrlSelector(key) }
    }

    // SwiftDraw fork change. Unitless SVG numbers must consume the entire token.
    static func parseNonnegativeNumber(_ text: String) -> DOM.Float? {
        var scanner = XMLParser.Scanner(text: text)
        guard let number = try? scanner.scanFloat(), scanner.isEOF, number >= 0 else { return nil }
        return number
    }

    func parsePresentationAttributes(_ att: any AttributeParser) throws -> DOM.PresentationAttributes {
        var el = DOM.PresentationAttributes()

        el.opacity = opacity(att, "opacity")
        el.display = lenient { try att.parseRaw("display") }
        el.visibility = lenient { try att.parseRaw("visibility") }
        el.color = lenient { try att.parseColor("color") }

        el.stroke = lenient { try att.parseFill("stroke") }
        // a negative stroke-width is an error: drop it (SVG 1.1 §11.4); absolute units in px,
        // `em` and `%` are kept for LayerTree to resolve
        el.strokeWidth = lenient { try att.parseString("stroke-width") as String? }
            .flatMap(Self.parseDashLength)
            .flatMap { $0.isNegative ? nil : $0 }
        el.strokeOpacity = opacity(att, "stroke-opacity")
        el.strokeLineCap = lenient { try att.parseRaw("stroke-linecap") }
        el.strokeLineJoin = lenient { try att.parseRaw("stroke-linejoin") }
        el.strokeMiterLimit = lenient { try att.parseString("stroke-miterlimit") as String? }
            .flatMap(Self.parseNonnegativeNumber)

        // an invalid dash value is dropped (inherited), never fatal for the document
        if let dash = lenient({ try att.parseString("stroke-dasharray") as String? }) {
            el.strokeDashArray = Self.parseDashArray(dash)
        }
        if let offset = lenient({ try att.parseString("stroke-dashoffset") as String? }) {
            el.strokeDashOffset = Self.parseDashLength(offset)
        }

        el.fill = lenient { try att.parseFill("fill") }
        el.fillOpacity = opacity(att, "fill-opacity")
        el.fillRule = lenient { try att.parseRaw("fill-rule") }

        el.fontFamily = lenient { try att.parseFontFamily("font-family") }
        // kept unresolved: `em`, `%`, keywords and `larger` are relative to the parent's font-size
        el.fontSize = lenient { try att.parseString("font-size") as String? }.flatMap(DOM.FontSize.init)
        el.fontWeight = lenient { try att.parseString("font-weight") as String? }.flatMap(DOM.FontWeight.init)
        el.fontStyle = lenient { try att.parseString("font-style") as String? }.flatMap(DOM.FontStyle.init)
        el.textAnchor = lenient { try att.parseRaw("text-anchor") }
        let textDecoration =
            lenient { try att.parseString("text-decoration-line") as String? }
            ?? lenient { try att.parseString("text-decoration") as String? }
        el.textDecoration = textDecoration.flatMap(DOM.TextDecoration.init(css:))
        el.writingMode = lenient { try att.parseString("writing-mode") as String? }
            .flatMap(DOM.WritingMode.init(css:))
        el.textOrientation =
            lenient { try att.parseString("text-orientation") as String? }
            .flatMap(DOM.TextOrientation.init(css:))
            ?? lenient { try att.parseString("glyph-orientation-vertical") as String? }
            .flatMap(DOM.TextOrientation.init(legacy:))
        el.direction = lenient { try att.parseRaw("direction") }
        el.unicodeBidi = lenient { try att.parseString("unicode-bidi") as String? }
            .flatMap { DOM.UnicodeBidi(rawValue: XMLParser.Attributes.removingImportant(from: $0).lowercased()) }
        el.dominantBaseline = lenient { try att.parseString("dominant-baseline") as String? }
            .flatMap { DOM.TextBaseline(css: XMLParser.Attributes.removingImportant(from: $0)) }
        el.alignmentBaseline = lenient { try att.parseString("alignment-baseline") as String? }
            .flatMap { DOM.TextBaseline(css: XMLParser.Attributes.removingImportant(from: $0)) }
        el.baselineShift = lenient { try att.parseString("baseline-shift") as String? }
            .flatMap { DOM.BaselineShift(css: XMLParser.Attributes.removingImportant(from: $0)) }
        // a percentage is of the viewport width, as for other horizontal lengths (as resvg; CSS Text 4
        // makes it a percentage of the font-size)
        let viewportWidth = lengthContext.viewports.last?.width
        func spacing(_ key: String) -> DOM.DashLength? {
            guard let length = lenient({ try att.parseString(key) as String? }).flatMap(Self.parseSpacing) else {
                return nil
            }
            guard case .percentage(let percent) = length else { return length }
            return viewportWidth.map { .absolute(percent / 100 * $0) }
        }
        el.letterSpacing = spacing("letter-spacing")
        el.wordSpacing = spacing("word-spacing")
        el.whiteSpace = lenient { try att.parseString("white-space") as String? }.flatMap {
            DOM.WhiteSpace(css: XMLParser.Attributes.removingImportant(from: $0))
        }

        if let val = try? att.parseString("transform") {
            // `none` is the identity, and still overrides a lower rule
            el.transform = Self.isNone(val) ? [] : try? parseTransform(val)
        }
        // not inherited: it only applies to the element's own transform
        el.transformOrigin = lenient { try att.parseString("transform-origin") as String? }.flatMap(
            parseTransformOrigin
        )
        el.transformBox = lenient { try att.parseString("transform-box") }.flatMap(DOM.TransformBox.init(css:))

        el.clipPath = urlOrNone(att, "clip-path")
        el.clipRule = lenient { try att.parseRaw("clip-rule") }
        el.mask = urlOrNone(att, "mask")
        el.maskType = lenient { try att.parseRaw("mask-type") }
        el.colorInterpolation = lenient { try att.parseRaw("color-interpolation") }
        el.filter = lenient { try att.parseString("filter") as String? }.flatMap {
            try? Self.parseFilterValue(XMLParser.Attributes.removingImportant(from: $0))
        }
        el.overflow = lenient { try att.parseRaw("overflow") }

        el.markerStart = urlOrNone(att, "marker-start")
        el.markerMid = urlOrNone(att, "marker-mid")
        el.markerEnd = urlOrNone(att, "marker-end")
        // SVG 2 §13.6: an invalid value is dropped, so the inherited order applies
        el.paintOrder = lenient { try att.parseString("paint-order") as String? }.flatMap {
            DOM.PaintOrder(XMLParser.Attributes.removingImportant(from: $0))
        }
        el.shapeRendering = lenient { try att.parseString("shape-rendering") as String? }
            .flatMap(DOM.ShapeRendering.init(css:))
        el.vectorEffect = lenient { try att.parseString("vector-effect") }.flatMap(DOM.VectorEffect.init(css:))

        el.stopColor = lenient { try att.parseFill("stop-color").getColor() }
        el.stopOpacity = opacity(att, "stop-opacity")

        return el
    }

    /// SVG 2 §5.8: `systemLanguage` and `requiredExtensions` are kept as written and evaluated when
    /// rendering. `requiredFeatures` was removed in SVG 2 and browsers treat it as true, so it is ignored.
    func parseConditionalAttributes(_ att: any AttributeParser, into element: DOM.GraphicsElement) {
        element.systemLanguage = try? att.parseString("systemLanguage")
        element.requiredExtensions = try? att.parseString("requiredExtensions")
    }

    func parseElementAttributes(_ att: any AttributeParser) throws -> any ElementAttributes {
        var el = ElementAtt()
        el.id = try? att.parseString("id")
        el.class = try? att.parseString("class")
        return el
    }

    private struct ElementAtt: ElementAttributes {
        var id: String?
        var `class`: String?
    }

    func parseFontFace(_ att: any AttributeParser) throws -> DOM.FontFace {
        var face = try DOM.FontFace(
            family: att.parseString("font-family").unquoted,
            src: att.parseFontSource("src"),
            weight: (try? att.parseString("font-weight")).flatMap(Self.parseFontFaceWeight) ?? 400...400,
            style: (try? att.parseString("font-style")).flatMap(DOM.FontStyle.init) ?? .normal
        )
        // SwiftDraw fork change. An invalid range invalidates only this descriptor.
        if let text: String = try? att.parseString("unicode-range"),
            let range = DOM.FontFace.UnicodeRange(text)
        {
            face.unicodeRange = range
        }
        return face
    }

    /// Splits a `src` list at its top-level commas. Commas inside `url(…)` (data URLs) or quotes are kept.
    static func splitFontSources(_ text: String) -> [String] {
        var entries = [String]()
        var current = ""
        var depth = 0
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "(" {
                depth += 1
            } else if character == ")" {
                depth = max(0, depth - 1)
            } else if character == "," && depth == 0 {
                // SwiftDraw fork change. Charge even empty entries before growing the source list.
                guard SVGResourceBudget.spend(128) else { return [] }
                entries.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        guard SVGResourceBudget.spend(128) else { return [] }
        entries.append(current)
        return
            entries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The `font-weight` descriptor of `@font-face`: a weight, or two for a variable font's range (`100 900`).
    /// `bolder` and `lighter` are not valid here.
    static func parseFontFaceWeight(_ text: String) -> ClosedRange<Int>? {
        // SwiftDraw fork change. After the second split, the unsplit suffix may contain only trailing spaces.
        let words = text.split(separator: " ", maxSplits: 2)
        guard words.count <= 2 || words[2].allSatisfy({ $0 == " " }) else { return nil }
        let weights = words.prefix(2).map { DOM.FontWeight(String($0)) }
        func number(_ weight: DOM.FontWeight?) -> Int? {
            switch weight {
            case .normal: return 400
            case .bold: return 700
            case .number(let value): return value
            default: return nil
            }
        }
        switch weights.count {
        case 1:
            return number(weights[0]).map { $0...$0 }
        case 2:
            guard let a = number(weights[0]), let b = number(weights[1]) else { return nil }
            return min(a, b)...max(a, b)
        default:
            return nil
        }
    }

    package static func logParsingError(
        for error: any Swift.Error,
        filename: String?,
        parsing element: XML.Element? = nil
    ) {
        if let diagnostics = LogSink.diagnostics, let element {
            diagnostics(
                .invalidElement(
                    name: element.name,
                    line: element.parsedLocation?.line,
                    column: element.parsedLocation?.column
                )
            )
            return
        }
        LogSink.error(makeParsingErrorMessage(for: error, filename: filename, parsing: element))
    }

    package static func makeParsingErrorMessage(
        for error: any Swift.Error,
        filename: String?,
        parsing element: XML.Element? = nil
    ) -> String {
        let elementName = element.map { "<\($0.name)>" } ?? ""
        let filename = filename ?? ""
        switch error {
        case let XMLParser.Error.invalidDocument(error, element, line, column):
            let element = element.map { "<\($0)>" } ?? ""
            if let error = error {
                return "[parsing error] \(filename) \(element) line: \(line) column: \(column) error: \(error)"
            } else {
                return "[parsing error] \(filename) \(element) line: \(line) column: \(column)"
            }
        case let XMLParser.Error.invalidElement(name, error, line, column):
            if let line = line {
                return "[parsing error] \(filename) <\(name)> line: \(line) column: \(column ?? -1) error: \(error)"
            } else {
                return "[parsing error] \(filename) <\(name)> error: \(error)"
            }
        default:
            if let location = element?.parsedLocation {
                return
                    "[parsing error] \(filename) \(elementName) line: \(location.line) column: \(location.column) error: \(error)"
            } else {
                return "[parsing error] \(filename) \(elementName) error: \(error)"
            }
        }
    }
}

extension DOM.PresentationAttributes {

    mutating func updateAttributes(from attributes: Self) {
        opacity = attributes.opacity
        display = attributes.display
        visibility = attributes.visibility
        color = attributes.color
        stroke = attributes.stroke
        strokeWidth = attributes.strokeWidth
        strokeOpacity = attributes.strokeOpacity
        strokeLineCap = attributes.strokeLineCap
        strokeLineJoin = attributes.strokeLineJoin
        strokeDashArray = attributes.strokeDashArray
        strokeDashOffset = attributes.strokeDashOffset
        fill = attributes.fill
        fillOpacity = attributes.fillOpacity
        fillRule = attributes.fillRule
        fontFamily = attributes.fontFamily
        fontSize = attributes.fontSize
        lineHeight = attributes.lineHeight
        transform = attributes.transform
        clipPath = attributes.clipPath
        clipRule = attributes.clipRule
        mask = attributes.mask
        filter = attributes.filter
    }
}
