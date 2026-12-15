//
//  Parser.XML.Text.swift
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

import Foundation

extension XMLParser {

    func parseText(_ att: any AttributeParser, element: XML.Element) throws -> DOM.Text? {
        let whiteSpace = parseWhiteSpace(element, att: att) ?? .collapse
        if element.children.contains(where: { $0.name == "textPath" }) {
            var omitted = [DOM.Text.Section]()
            let sections = try parseTextSections(element, whiteSpace: whiteSpace, omitted: &omitted)
            guard !sections.isEmpty || !omitted.isEmpty else { return nil }
            let text = DOM.Text(runs: sections.flatMap(\.runs))
            text.sections = sections
            text.omittedSections = omitted
            applyPositions(att, to: text)
            return text
        }

        let runs = DOM.TextRun.collapsingWhitespace(try parseTextRuns(element), whiteSpace: whiteSpace)
        guard DOM.TextRun.hasContent(runs) else { return nil }
        let text = DOM.Text(runs: runs)
        applyPositions(att, to: text)
        return text
    }

    func parseAnchor(_ att: any AttributeParser, element: XML.Element) throws -> DOM.Anchor? {
        let anchor = DOM.Anchor()
        // an <a> without a valid href (or xlink:href) is a plain group (SVG 2)
        anchor.href = try? att.parseHref()
        return anchor
    }

    /// A path establishes its own text chunk. Straight runs before and after it still draw.
    private func parseTextSections(
        _ element: XML.Element,
        whiteSpace: DOM.WhiteSpace,
        omitted: inout [DOM.Text.Section]
    ) throws -> [DOM.Text.Section] {
        var sections = [DOM.Text.Section]()
        var inline = [DOM.TextRun]()
        func flush(before path: DOM.TextPath? = nil) {
            // The new baseline starts at the path endpoint. Whitespace before a
            // following word still separates it from the preceding path text.
            guard !inline.isEmpty else { return }
            var trimLeading = true
            if case .path(let previous)? = sections.last {
                // A preserved trailing space on the path already consumed a separator.
                trimLeading = DOM.TextRun.lastPosition(in: previous.runs) == " "
            }
            let runs = DOM.TextRun.collapsingWhitespace(
                inline,
                whiteSpace: whiteSpace,
                trimLeading: trimLeading,
                before: path
            )
            if DOM.TextRun.hasContent(runs, includingMissing: false) {
                sections.append(.inline(runs))
            } else if DOM.TextRun.hasContent(runs) {
                omitted.append(.inline(runs))
            }
            inline.removeAll(keepingCapacity: true)
        }
        for node in element.nodes {
            if case .element(let child) = node, child.name == "textPath" {
                guard let path = try parseTextPath(child, inheriting: whiteSpace) else { continue }
                guard path.path != nil || path.href != nil,
                    DOM.TextRun.hasContent(path.runs, includingMissing: false)
                else {
                    omitted.append(.path(path))
                    continue
                }
                flush(before: path)
                sections.append(.path(path))
            } else if let run = try parseTextRun(node) {
                inline.append(run)
            }
        }
        flush()
        return sections
    }

    /// A `<textPath>` with its runs of text and `<tspan>`, or nil when it has no characters to draw.
    func parseTextPath(_ e: XML.Element, inheriting whiteSpace: DOM.WhiteSpace = .collapse) throws -> DOM.TextPath? {
        let att = try parseAttributes(e)
        let inheritedSize = lengthContext.fontSize
        defer { lengthContext.fontSize = inheritedSize }
        lengthContext.fontSize = try textFontSize(e)
        let runs = DOM.TextRun.collapsingWhitespace(
            try parseTextRuns(e),
            whiteSpace: parseWhiteSpace(e, att: att) ?? whiteSpace
        )
        guard DOM.TextRun.hasContent(runs) else { return nil }

        let textPath = DOM.TextPath(href: try? att.parseHref(), runs: runs)
        (textPath.textLength, textPath.lengthAdjust) = parseTextLength(att)
        // SVG 2: a `path` attribute takes precedence over `href`
        if let data = e.attributes["path"] {
            textPath.path = try? parsePath(from: data)
        }
        textPath.startOffset = try? att.parse("startOffset") { try parseTextPathOffset($0) }
        textPath.side = e.attributes["side"].flatMap {
            DOM.TextPath.Side(rawValue: $0.trimmingCharacters(in: .whitespaces))
        }
        try applyTextContentAttributes(of: e, att: att, to: textPath)
        return textPath
    }

    /// Percentages refer to the measured path. All other units, including em
    /// and ex, resolve in the font context of the textPath itself.
    private func parseTextPathOffset(_ value: String) throws -> DOM.TextPath.Offset {
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.hasSuffix("%") {
            var scanner = XMLParser.Scanner(text: token)
            let percent = DOM.Float(try scanner.scanDouble())
            guard percent.isFinite, scanner.scanStringIfPossible("%"), scanner.isEOF else {
                throw XMLParser.Error.invalid
            }
            return .percentage(percent)
        }
        let length = try resolveLength(token, .horizontal)
        guard length.isFinite else { throw XMLParser.Error.invalid }
        return .length(length)
    }

    /// SwiftDraw fork change. Preserve inline links and local text references in document order.
    func parseTextRuns(_ e: XML.Element) throws -> [DOM.TextRun] {
        try e.nodes.compactMap(parseTextRun)
    }

    private func parseTextRun(_ node: XML.Element.Node) throws -> DOM.TextRun? {
        switch node {
        case .text(let text):
            return .text(text)
        case .element(let child) where ["tspan", "a", "tref"].contains(child.name):
            return .span(try parseTextSpan(child))
        case .element:
            // Other children (<title>, <desc>, nested <textPath>…) draw nothing.
            return nil
        }
    }

    private func textFontSize(_ e: XML.Element) throws -> DOM.Float {
        fontSize(
            attributes: try parsePresentationAttributes(e),
            style: parseStyleDeclarations(e),
            matched: styleContext.matcher?.match(e),
            inheriting: lengthContext.fontSize
        )
    }

    func parseTextSpan(_ e: XML.Element) throws -> DOM.TextSpan {
        let att = try parseAttributes(e)
        let inheritedSize = lengthContext.fontSize
        defer { lengthContext.fontSize = inheritedSize }
        lengthContext.fontSize = try textFontSize(e)

        let span = DOM.TextSpan()
        try applyTextContentAttributes(of: e, att: att, to: span)
        span.whiteSpace = parseWhiteSpace(e, att: att)
        if e.name == "tref" {
            if DOM.presentationAttributes(for: span, styles: []).display == DOM.DisplayMode.none { return span }
            if let runs = try referencedText(att) {
                span.runs = runs
            } else {
                span.unresolvedReference = true
            }
        } else {
            span.runs = try parseTextRuns(e)
        }
        // A link supplies style without navigation or position lists.
        if e.name == "a" { return span }
        span.xList = parseDefaultedLengthList(att, "x", .horizontal) ?? []
        span.yList = parseDefaultedLengthList(att, "y", .vertical) ?? []
        span.dxList = parseDefaultedLengthList(att, "dx", .horizontal) ?? []
        span.dyList = parseDefaultedLengthList(att, "dy", .vertical) ?? []
        span.rotateList = parseNumberList(att, "rotate") ?? []
        (span.textLength, span.lengthAdjust) = parseTextLength(att)
        return span
    }

    /// SVG 1.1 §10.6. Only character data is inserted. Do not import styles or positions from
    /// the target, expand nested references, cross a foreign namespace or load another file.
    private func referencedText(_ attributes: any AttributeParser) throws -> [DOM.TextRun]? {
        try SVGResourceBudget.charge(.references, 1)
        guard let href = try? attributes.parseHref(), href.absoluteString.hasPrefix("#"),
            let id = href.fragmentID, !id.isEmpty, let source = referenceContext.firstWithID[id]
        else {
            return nil
        }
        var text = ""
        var pending = [XML.Element.Node.element(source)]
        while let node = pending.popLast() {
            switch node {
            case .element(let element):
                guard element.name != "foreignObject" else { continue }
                try SVGResourceBudget.charge(.work, element.nodes.count + 1)
                pending.append(contentsOf: element.nodes.reversed())
            case .text(let value):
                try SVGResourceBudget.charge(.work, value.utf8.count)
                text.append(value)
            }
        }
        return text.isEmpty ? [] : [.text(text)]
    }

    /// CSS `white-space`, else `xml:space`; nil when neither is set, and the parent's applies.
    func parseWhiteSpace(_ e: XML.Element, att: any AttributeParser) -> DOM.WhiteSpace? {
        if let value = try? att.parseString("white-space") {
            switch XMLParser.Attributes.removingImportant(from: value).trimmingCharacters(in: .whitespaces).lowercased()
            {
            case "pre", "pre-wrap", "break-spaces":
                return .preserve
            case "normal", "nowrap", "pre-line":
                return .collapse
            default:
                break
            }
        }
        switch e.attributes["xml:space"]?.trimmingCharacters(in: .whitespaces) {
        case "preserve":
            return .preserve
        case "default":
            return .collapse
        default:
            return nil
        }
    }

    /// id, class, presentation attributes and style of a `<textPath>` or `<tspan>`
    func applyTextContentAttributes(of e: XML.Element, att: any AttributeParser, to element: DOM.GraphicsElement) throws
    {
        let elementAtt = try parseElementAttributes(att)
        element.id = elementAtt.id
        element.class = elementAtt.class
        element.attributes = try parsePresentationAttributes(e)
        applyStyle(of: e, to: element)
    }

    func parseText(_ att: any AttributeParser, value: String) throws -> DOM.Text {
        let element = DOM.Text(value: value)
        applyPositions(att, to: element)
        return element
    }

    /// SVG 2 §11.5.2: x, y, dx, dy and rotate are lists, one value per character.
    func applyPositions(_ att: any AttributeParser, to element: DOM.Text) {
        element.xList = parseDefaultedLengthList(att, "x", .horizontal) ?? []
        element.yList = parseDefaultedLengthList(att, "y", .vertical) ?? []
        element.dxList = parseDefaultedLengthList(att, "dx", .horizontal) ?? []
        element.dyList = parseDefaultedLengthList(att, "dy", .vertical) ?? []
        element.rotateList = parseNumberList(att, "rotate") ?? []
        (element.textLength, element.lengthAdjust) = parseTextLength(att)
        element.x = element.xList.first
        element.y = element.yList.first
    }

    /// A `<list-of-lengths>` separated by commas and/or whitespace; nil when missing or any value is invalid.
    func parseDefaultedLengthList(
        _ att: any AttributeParser,
        _ key: String,
        _ direction: LengthDirection
    ) -> [DOM.Coordinate]? {
        try? att.parse(key) { try parseLengthList($0, direction) } as [DOM.Coordinate]?
    }

    /// `textLength` (a non-negative length; `inherit` and invalid values are ignored) and `lengthAdjust`
    func parseTextLength(_ att: any AttributeParser) -> (DOM.Coordinate?, DOM.LengthAdjust?) {
        let length = (try? att.parse("textLength") { try resolveLength($0, .horizontal) } as DOM.Coordinate?)
            .flatMap { $0 }
            .flatMap { $0 >= 0 && $0.isFinite ? $0 : nil }
        let adjust = (try? att.parseString("lengthAdjust")).flatMap {
            DOM.LengthAdjust(rawValue: $0.trimmingCharacters(in: .whitespaces))
        }
        return (length, adjust)
    }

    /// A `<list-of-numbers>` such as `rotate`; nil when missing or any value is invalid (`5mm`).
    func parseNumberList(_ att: any AttributeParser, _ key: String) -> [DOM.Float]? {
        guard let value = try? att.parseString(key) else { return nil }
        return try? Self.parseList(value) { token in
            var scanner = XMLParser.Scanner(text: token)
            let number = try scanner.scanDouble()
            guard scanner.isEOF else { throw XMLParser.Error.invalid }
            return DOM.Float(number)
        }
    }

    func parseLengthList(_ value: String, _ direction: LengthDirection) throws -> [DOM.Coordinate] {
        try Self.parseList(value) { try resolveLength($0, direction) }
    }
}

package extension DOM.TextRun {

    /// CSS Text 3 §4.1.1 ignores bidi formatting characters during whitespace processing.
    /// A single-line label also discards soft hyphens. Retain the marks for shaping.
    static func occupiesTextPosition(_ character: Character) -> Bool {
        guard !character.isASCII, let scalar = character.unicodeScalars.first else { return true }
        return scalar.value != 0x00AD && !scalar.properties.isBidiControl
    }

    fileprivate static func lastPosition(in runs: [DOM.TextRun]) -> Character? {
        for run in runs.reversed() {
            switch run {
            case .text(let text):
                if let last = text.last(where: occupiesTextPosition) { return last }
            case .span(let span):
                if participatesInSpacing(span), let last = lastPosition(in: span.runs) { return last }
            case .spaceBeforePath:
                continue
            }
        }
        return nil
    }

    /// Preserve a missing reference even if it is the only part of the label.
    /// Selection, display and inherited visibility are resolved by the layer builder.
    static func hasContent(_ runs: [DOM.TextRun], includingMissing: Bool = true) -> Bool {
        runs.contains { run in
            switch run {
            case .text(let text): !text.isEmpty
            case .spaceBeforePath: false
            case .span(let span):
                (includingMissing && span.unresolvedReference)
                    || hasContent(span.runs, includingMissing: includingMissing)
            }
        }
    }

    /// The label text without conditional separators at path boundaries.
    static func plainText(of runs: [DOM.TextRun]) -> String {
        runs.map { run in
            switch run {
            case .text(let text): return text
            case .spaceBeforePath: return ""
            case .span(let span): return plainText(of: span.runs)
            }
        }.joined()
    }

    /// SVG 1.1 §10.15 white space. Where it collapses (xml:space="default"), newlines and tabs become
    /// spaces, runs of spaces collapse to one across element boundaries, and leading and trailing spaces
    /// of the whole text are removed. Where it is preserved, each newline and tab is a space and every
    /// space is kept. A `<tspan>` may change the mode for its own characters.
    static func collapsingWhitespace(
        _ runs: [DOM.TextRun],
        whiteSpace: DOM.WhiteSpace = .collapse,
        trimLeading: Bool = true,
        before path: DOM.TextPath? = nil
    ) -> [DOM.TextRun] {
        var previousIsSpace = trimLeading
        var collapsed = collapse(runs, whiteSpace: whiteSpace, previousIsSpace: &previousIsSpace)
        trimTrailingSpace(&collapsed, whiteSpace: whiteSpace, before: path)
        return collapsed
    }

    private static func collapse(
        _ runs: [DOM.TextRun],
        whiteSpace: DOM.WhiteSpace,
        previousIsSpace: inout Bool
    ) -> [DOM.TextRun] {
        runs.map { run in
            switch run {
            case .text(let text):
                var result = ""
                for character in text {
                    if isXMLSpace(character) {
                        if whiteSpace == .preserve || !previousIsSpace { result.append(" ") }
                        previousIsSpace = true
                    } else {
                        result.append(character)
                        if occupiesTextPosition(character) { previousIsSpace = false }
                    }
                }
                return .text(result)
            case .spaceBeforePath:
                previousIsSpace = true
                return run
            case .span(let span):
                // Keep the span in the DOM. Only content in the rendering tree
                // can consume a separator or start the next visible word.
                var endsInSpace = previousIsSpace
                span.runs = collapse(
                    span.runs,
                    whiteSpace: span.whiteSpace ?? whiteSpace,
                    previousIsSpace: &endsInSpace
                )
                if participatesInSpacing(span) { previousIsSpace = endsInSpace }
                return .span(span)
            }
        }
    }

    /// Parsed spans already have their stylesheet matches, including important
    /// declarations. Visibility and paint do not remove characters from layout.
    private static func participatesInSpacing(_ span: DOM.TextSpan) -> Bool {
        DOM.presentationAttributes(for: span, styles: []).display != DOM.DisplayMode.none
    }

    /// XML white space only: a no-break space (U+00A0) is a character like any other
    private static func isXMLSpace(_ character: Character) -> Bool {
        character == " " || character == "\n" || character == "\t" || character == "\r" || character == "\r\n"
    }

    /// Removes the collapsible space at the end of the last characters; true once characters were found.
    @discardableResult
    private static func trimTrailingSpace(
        _ runs: inout [DOM.TextRun],
        whiteSpace: DOM.WhiteSpace,
        before path: DOM.TextPath?
    ) -> Bool {
        for index in runs.indices.reversed() {
            switch runs[index] {
            case .text(let text):
                guard let last = text.lastIndex(where: occupiesTextPosition) else { continue }
                guard whiteSpace == .collapse, text[last] == " " else { return true }
                // The space is interior when the next path participates (SVG 2 text
                // layout, steps 1–3). Keep any trailing direction marks after it.
                let prefix = text[..<last]
                let marks = text[text.index(after: last)...]
                if let path {
                    runs[index] = .text(String(prefix))
                    runs.insert(.spaceBeforePath(path), at: index + 1)
                    if !marks.isEmpty { runs.insert(.text(String(marks)), at: index + 2) }
                    return true
                }
                runs[index] = .text(String(prefix) + marks)
                if prefix.contains(where: occupiesTextPosition) { return true }
            case .spaceBeforePath:
                return true
            case .span(let span):
                guard participatesInSpacing(span) else { continue }
                if trimTrailingSpace(&span.runs, whiteSpace: span.whiteSpace ?? whiteSpace, before: path) {
                    return true
                }
            }
        }
        return false
    }
}
