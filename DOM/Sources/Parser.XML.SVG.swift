//
//  Parser.XML.SVG.swift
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

package extension XMLParser {

    func parseSVG(_ e: XML.Element) throws -> DOM.SVG {
        guard e.name == "svg" else {
            throw Error.invalid
        }

        let isRoot = lengthContext.viewports.isEmpty
        var metadata = SVGRootMetadata<XML.Element>()
        // SwiftDraw fork change. Reset document units even if indexing a root fails.
        defer {
            if isRoot {
                styleContext.matcher = nil
                lengthContext.document = .init()
                lengthContext.font = .init()
                lengthContext.symbolViewports = [:]
                lengthContext.definitionFonts = [:]
                lengthContext.reportedCoordinates = [:]
                referenceContext.firstWithID = [:]
                referenceContext.elements = [:]
            }
        }
        let (svg, att) = try prepareViewport(e, isRoot: isRoot, metadata: &metadata)
        lengthContext.viewports.append(Self.contentViewport(viewBox: svg.viewBox, width: svg.width, height: svg.height))
        defer { lengthContext.viewports.removeLast() }
        svg.childElements = try parseGraphicsElements(e.children)
        try finishViewport(svg, element: e, attributes: att)

        if isRoot {
            (svg.title, svg.accessibilityLabel, svg.accessibilityDescription) = try metadata.resolve(
                e,
                using: .xml,
                title: e.children.first { $0.name == "title" }?.innerText,
                description: e.children.first { $0.name == "desc" }?.innerText
            )
            try parseUnreachedElements(within: e)
            svg.elementsByID = referenceContext.elements
        }

        return svg
    }

    // SwiftDraw fork change. Root sizing and CSS resolution allocate large temporary
    // presentation values. Release them before parsing another viewport.
    private func prepareViewport(
        _ e: XML.Element,
        isRoot: Bool,
        metadata: inout SVGRootMetadata<XML.Element>
    ) throws -> (DOM.SVG, Attributes) {
        if isRoot {
            // Media queries come before any style, so only the attributes of the root can set its size.
            let size = rootSize(
                width: e.attributes["width"],
                height: e.attributes["height"],
                viewBox: e.attributes["viewBox"].flatMap { try? parseViewBox($0) }
            )
            styleContext.viewport = size.width.flatMap { width in size.height.map { .init(width: width, height: $0) } }
        }
        let styles = parseStyleSheetElements(within: e)
        var rootAttributes: DOM.PresentationAttributes?
        var needsDefinitionLengths = false
        if isRoot {
            try metadata.readReferences(in: e, using: .xml)
            // selectors are matched against the whole document tree before its elements are parsed
            styleContext.matcher = DOM.StyleSheet.Matcher(sheets: styles, root: e)
            let attributes = cascadedAttributes(e)
            rootAttributes = attributes
            lengthContext.document = .init(
                root: attributes,
                viewport: defaultViewport,
                fonts: DOM.DocumentLengths.makeFonts?(styles)
            )
            lengthContext.font = lengthContext.document.root
            referenceContext.firstWithID = try Self.firstElementsWithID(
                within: e,
                metadata: &metadata,
                needsDefinitionLengths: &needsDefinitionLengths
            )
        }

        // SwiftDraw fork change. The root also participates in the cascade.
        // Resolve its sizing properties after indexing styles and computing its font.
        let att = try parseAttributes(e)
        let widthRaw = try? att.parseString("width")
        let heightRaw = try? att.parseString("height")
        // SwiftDraw fork change. An invalid viewBox counts as absent, as on a symbol, pattern or marker.
        let viewBox = (try? att.parseString("viewBox")).flatMap { try? parseViewBox($0) }

        let svg: DOM.SVG
        if let parent = lengthContext.viewports.last {
            // SVG 1.1 §7.9: a nested <svg> resolves its percentages against the enclosing viewport,
            // and a missing (or invalid) width or height is 100%
            let (width, height) = nestedSize(widthRaw: widthRaw, heightRaw: heightRaw, parent: parent)
            svg = DOM.SVG(width: width, height: height)
            svg.x = parseDefaultedLength(att, "x", .horizontal)
            svg.y = parseDefaultedLength(att, "y", .vertical)
        } else {
            let (width, height) = rootSize(width: widthRaw, height: heightRaw, viewBox: viewBox)
            guard let w = width else {
                throw XMLParser.Error.unresolvableDimension(
                    reason: makeUnresolvedReason(attribute: "width", raw: widthRaw, hasViewBox: viewBox != nil)
                )
            }
            guard let h = height else {
                throw XMLParser.Error.unresolvableDimension(
                    reason: makeUnresolvedReason(attribute: "height", raw: heightRaw, hasViewBox: viewBox != nil)
                )
            }

            // fractional sizes are kept, but a size past Int (or infinite or NaN) is rejected:
            // callers make pixel buffers from it, and Int(size) traps
            guard w >= 0, DOM.Length(exactly: w.rounded(.towardZero)) != nil else {
                throw Error.invalidAttribute(name: "width", value: widthRaw ?? "\(w)")
            }
            guard h >= 0, DOM.Length(exactly: h.rounded(.towardZero)) != nil else {
                throw Error.invalidAttribute(name: "height", value: heightRaw ?? "\(h)")
            }
            // SwiftDraw fork change. Constrain the resolved viewport, including a side inferred from the viewBox.
            guard let side = Int(exactly: max(w, h).rounded(.up)),
                SVGResourceBudget.allows(.dimension, side)
            else {
                try SVGResourceBudget.check()
                throw Error.invalid
            }

            // SwiftDraw fork change. x and y have no effect on an outermost <svg> (SVG 1.1 §5.1.2).
            svg = DOM.SVG(width: w, height: h)
        }

        if let rootAttributes {
            let viewport = Viewport(width: svg.width, height: svg.height)
            svg.fontMeasurements = lengthContext.document.fonts
            lengthContext.document = .init(root: rootAttributes, viewport: viewport, fonts: svg.fontMeasurements)
            lengthContext.font = lengthContext.document.root
            if needsDefinitionLengths { try indexDefinitionLengths(in: e, hasStyles: !styles.isEmpty) }
        }
        svg.viewBox = viewBox
        svg.styles = styles
        return (svg, att)
    }

    private func finishViewport(_ svg: DOM.SVG, element e: XML.Element, attributes att: Attributes) throws {
        svg.preserveAspectRatio = parsePreserveAspectRatio(try? att.parseString("preserveAspectRatio"))

        svg.defs = try parseSVGDefs(e)

        // attributes and style="" stay separate so stylesheet rules fall between them
        svg.attributes = try parsePresentationAttributes(e)
        applyStyle(of: e, to: svg)
        parseConditionalAttributes(att, into: svg)
    }

    /// The XML elements that are the first in the document with their id: as `getElementById`,
    /// a `<use>` references only the first, whatever its kind.
    private static func firstElementsWithID(
        within root: XML.Element,
        metadata: inout SVGRootMetadata<XML.Element>,
        needsDefinitionLengths: inout Bool
    ) throws -> [String: XML.Element] {
        var first = [String: XML.Element]()
        var stack = [(root, false)]
        while let (element, insideCode) = stack.popLast() {
            if !needsDefinitionLengths && (element.name == "use" || indexesFont(of: element.name)) {
                needsDefinitionLengths = true
            }
            // SwiftDraw fork change. A malformed script or style may itself contain XML elements
            // with IDs. Keep the graphics index intact while excluding those bodies from speech.
            let excluded = insideCode || element.name == "script" || element.name == "style"
            if let id = element.attributes["id"] {
                if first[id] == nil { first[id] = element }
                try metadata.record(id, element: element, isRoot: element === root, excluded: excluded)
            }
            for child in element.children.reversed() {
                stack.append((child, excluded))
            }
        }
        return first
    }

    /// Parses the graphics elements no other walk reaches, so a `<use>` can still reference them:
    /// those inside elements that are not rendered and are not containers, such as an unknown
    /// element (as Chrome and resvg). Each element is parsed at most once more.
    func parseUnreachedElements(within root: XML.Element) throws {
        // elements whose children are parsed as graphics elements by the other walks
        let walked: Set<String> = [
            "svg", "g", "a", "switch", "symbol", "defs", "clipPath", "mask", "pattern", "marker",
        ]
        var stack: [(element: XML.Element, reached: Bool)] = root.children.reversed().map { ($0, true) }
        while let (element, reached) = stack.popLast() {
            try SVGResourceBudget.check()
            let isWalked = walked.contains(element.name)
            let isGraphics = Self.graphicsElementNames.contains(element.name)
            let reachesChildren: Bool
            if reached {
                // text holds no graphics elements, and leaves no children
                guard isWalked || !isGraphics else { continue }
                reachesChildren = isWalked
            } else if isWalked && !isGraphics {
                // <defs>, <clipPath>, <mask>, <pattern> and <marker> are found anywhere in the document
                reachesChildren = true
            } else if isGraphics, let id = element.attributes["id"], referenceContext.firstWithID[id] === element {
                // parses (and registers) its subtree too
                _ = try parseGraphicsElements([element])
                continue
            } else {
                guard element.name != "text" else { continue }
                reachesChildren = false
            }
            for child in element.children.reversed() {
                stack.append((child, reachesChildren))
            }
        }
    }

    /// The elements `parseGraphicsElement(_:)` parses.
    static let graphicsElementNames: Set<String> = [
        "g", "line", "circle", "ellipse", "rect", "polyline", "polygon", "path", "text",
        "a", "use", "switch", "image", "foreignObject", "svg", "symbol",
    ]

    func parseViewBox(_ data: String?) throws -> DOM.SVG.ViewBox? {
        guard let data = data else { return nil }
        var scanner = XMLParser.Scanner(text: data)

        let x = try scanner.scanViewBoxCoordinate()
        let y = try scanner.scanViewBoxCoordinate()
        let width = try scanner.scanViewBoxCoordinate()
        let height = try scanner.scanCoordinate()

        guard scanner.isEOF else {
            throw Error.invalid
        }

        return DOM.SVG.ViewBox(x: x, y: y, width: width, height: height)
    }

    /// SwiftDraw fork change. `auto`, and a value in error such as `{{width}}`, count as absent (SVG 2 §8.2,
    /// "Error processing"). So does a percentage without a viewport to take it from.
    private func rootSize(
        width: String?,
        height: String?,
        viewBox: DOM.SVG.ViewBox?
    ) -> (width: DOM.Coordinate?, height: DOM.Coordinate?) {
        var width = width.flatMap { try? resolvedDimension($0, percentageOf: defaultViewport?.width) }
        var height = height.flatMap { try? resolvedDimension($0, percentageOf: defaultViewport?.height) }

        // only one side given: the other follows the viewBox's aspect ratio (SVG 2 §8.2, CSS
        // replaced elements with an intrinsic ratio), as in Chrome and Safari
        if let viewBox, viewBox.width > 0, viewBox.height > 0 {
            if let w = width, height == nil {
                height = DOM.Float(Double(w) * Double(viewBox.height) / Double(viewBox.width))
            } else if let h = height, width == nil {
                width = DOM.Float(Double(h) * Double(viewBox.width) / Double(viewBox.height))
            }
        }
        return (width ?? viewBox?.width ?? defaultViewport?.width, height ?? viewBox?.height ?? defaultViewport?.height)
    }

    private func validSide(_ value: DOM.Coordinate) -> DOM.Coordinate? {
        value.isFinite && value >= 0 ? value : nil
    }

    /// The size of a nested `<svg>` (SVG 1.1 §7.9): percentages resolve against the enclosing
    /// viewport, and a missing (or invalid) width or height is 100%.
    private func nestedSize(widthRaw: String?, heightRaw: String?, parent: Viewport) -> (DOM.Coordinate, DOM.Coordinate)
    {
        let width = widthRaw.flatMap { try? resolveLength($0, .horizontal) }.flatMap(validSide) ?? parent.width
        let height = heightRaw.flatMap { try? resolveLength($0, .vertical) }.flatMap(validSide) ?? parent.height
        return (width, height)
    }

    /// The viewport that percentages of an `<svg>`'s contents resolve against, in their user units.
    static func contentViewport(viewBox: DOM.SVG.ViewBox?, width: DOM.Coordinate, height: DOM.Coordinate) -> Viewport {
        if let viewBox, viewBox.width > 0, viewBox.height > 0 {
            return Viewport(width: viewBox.width, height: viewBox.height)
        }
        return Viewport(width: width, height: height)
    }

    /// Pushes the viewport `e` establishes when it is a nested `<svg>`, so that definitions
    /// collected from inside it (`parseSVGDefs` walks the whole document) see the viewport they
    /// are defined in. Returns whether the caller needs to pop a viewport.
    func pushViewport(of e: XML.Element) -> Bool {
        guard e.name == "svg", let parent = lengthContext.viewports.last,
            let att = try? parseAttributes(e)
        else {
            return false
        }
        let prior = useDefinitionFont(of: e)
        defer { lengthContext.font = prior }
        let (width, height) = nestedSize(
            widthRaw: try? att.parseString("width"),
            heightRaw: try? att.parseString("height"),
            parent: parent
        )
        let viewBox = (try? att.parseString("viewBox")).flatMap { try? parseViewBox($0) }
        lengthContext.viewports.append(Self.contentViewport(viewBox: viewBox, width: width, height: height))
        return true
    }

    // SwiftDraw fork change. An embedded document can use the entire XML depth allowance
    // while its parent images are still being built. Keep one cursor per level, with the
    // inherited state for its siblings. Returning nil prunes only this node's descendants.
    func walkDefinitions<Context>(
        in root: XML.Element,
        inheriting context: Context,
        visit: (XML.Element, Context) throws -> Context?
    ) throws {
        let initialDepth = lengthContext.viewports.count
        defer { lengthContext.viewports.removeLast(lengthContext.viewports.count - initialDepth) }
        var pending = [(children: root.children[...], state: context, pushed: false)]
        var visited = 0
        while var frame = pending.popLast() {
            guard let node = frame.children.popFirst() else {
                if frame.pushed { lengthContext.viewports.removeLast() }
                continue
            }
            pending.append(frame)
            visited += 1
            if visited.isMultiple(of: 256) { try SVGResourceBudget.check() }
            guard let next = try visit(node, frame.state) else { continue }
            let pushed = pushViewport(of: node)
            if !node.children.isEmpty {
                pending.append((node.children[...], next, pushed))
            } else if pushed {
                lengthContext.viewports.removeLast()
            }
        }
    }

    func walkGradients(
        named name: String,
        in root: XML.Element,
        visit: (XML.Element, [XML.Element]) throws -> Void
    ) throws {
        try walkDefinitions(in: root, inheriting: Ancestry(element: root, parent: nil)) { node, ancestors in
            if node.name == name {
                var path = [XML.Element]()
                var current: Ancestry? = ancestors
                while let ancestor = current {
                    path.append(ancestor.element)
                    current = ancestor.parent
                }
                try visit(node, path.reversed())
                return nil
            }
            if node.children.isEmpty { return ancestors }
            return Ancestry(element: node, parent: ancestors)
        }
    }

    func makeUnresolvedReason(attribute: String, raw: String?, hasViewBox: Bool) -> String {
        if let raw, raw.contains("%") {
            return
                "<svg> \(attribute)=\"\(raw)\" cannot be resolved without a viewBox or an explicit viewport (--size on the command line)"
        }
        if raw == nil {
            if hasViewBox {
                return "<svg> \(attribute) attribute is missing"
            }
            return
                "<svg> \(attribute) attribute is missing and no viewBox or explicit viewport (--size on the command line) was provided"
        }
        return "<svg> \(attribute)=\"\(raw ?? "")\" cannot be resolved"
    }

    // search all nodes within document for any defs
    // not just the <defs> node
    func parseSVGDefs(_ e: XML.Element) throws -> DOM.SVG.Defs {
        var defs = DOM.SVG.Defs()
        defs.linearGradients = try parseLinearGradients(e)
        defs.radialGradients = try parseRadialGradients(e)
        var containers = ReferencedContainers()
        try parseReferencedContainers(e, ancestry: Ancestry(element: e, parent: nil), into: &containers)
        defs.clipPaths = containers.clipPaths
        defs.masks = containers.masks
        defs.patterns = containers.patterns
        defs.markers = containers.markers
        defs.documentOrder = containers.documentOrder
        defs.filters = try parseFilters(e)

        defs.elements = try findDefElements(within: e).reduce(into: [String: DOM.GraphicsElement]()) {
            let defs = try parseDefsElements($1)
            $0.merge(defs, uniquingKeysWith: { lhs, _ in lhs })
        }

        return defs
    }

    func findDefElements(within element: XML.Element) -> [XML.Element] {
        var elements = [XML.Element]()
        var pending = [element.children[...]]
        while var children = pending.popLast() {
            guard let node = children.popFirst() else { continue }
            if !children.isEmpty { pending.append(children) }
            if node.name == "defs" {
                elements.append(node)
            } else if !node.children.isEmpty {
                pending.append(node.children[...])
            }
        }
        return elements
    }

    func parseDefsElements(_ e: XML.Element) throws -> [String: DOM.GraphicsElement] {
        guard e.name == "defs" else {
            throw Error.invalid
        }

        let prior = useDefinitionFont(of: e)
        defer { lengthContext.font = prior }
        var defs = Dictionary<String, DOM.GraphicsElement>()
        let elements = try parseGraphicsElements(e.children)

        for e in elements {
            // an element without an id can never be referenced; skip it rather than fail
            guard let id = e.id, defs[id] == nil else { continue }
            defs[id] = e
        }

        return defs
    }

    func parseClipPath(_ e: XML.Element) throws -> DOM.ClipPath {
        guard e.name == "clipPath" else { throw Error.invalid }

        let att = try parseAttributes(e)
        let id: String = try att.parseString("id")
        // an unknown value falls back to userSpaceOnUse rather than failing the document
        let units: DOM.ClipPath.Units? = (try? att.parseRaw("clipPathUnits")) ?? nil

        let children = try parseGraphicsElements(e.children)
        var clip = DOM.ClipPath(id: id, childElements: children)
        clip.clipPathUnits = units
        clip.class = e.attributes["class"]
        clip.attributes = (try? parsePresentationAttributes(e)) ?? DOM.PresentationAttributes()
        let style = parseStyleDeclarations(e)
        clip.style = style.normal
        clip.importantStyle = style.important
        clip.matchedStyle = styleContext.matcher?.match(e, using: self)
        return clip
    }

    func parseMask(_ e: XML.Element) throws -> DOM.Mask {
        guard e.name == "mask" else { throw Error.invalid }

        let att = try parseAttributes(e)
        let id: String = try att.parseString("id")

        let mask = DOM.Mask(id: id)
        mask.class = try att.parseString("class")
        mask.attributes = try parsePresentationAttributes(e)
        applyStyle(of: e, to: mask)
        mask.childElements = try parseGraphicsElements(e.children)
        // an unknown unit or an unparseable length is ignored and the spec default applies
        mask.viewport = lengthContext.viewports.last
        mask.maskUnits = (try? att.parseRaw("maskUnits")) ?? nil
        mask.maskContentUnits = (try? att.parseRaw("maskContentUnits")) ?? nil
        mask.x = e.attributes["x"].flatMap(XMLParser.parseDashLength)
        mask.y = e.attributes["y"].flatMap(XMLParser.parseDashLength)
        mask.width = e.attributes["width"].flatMap(XMLParser.parseDashLength)
        mask.height = e.attributes["height"].flatMap(XMLParser.parseDashLength)
        return mask
    }

    func parsePattern(_ e: XML.Element) throws -> DOM.Pattern {
        guard e.name == "pattern" else { throw Error.invalid }

        let att = try parseAttributes(e)
        var pattern = try parsePattern(att)
        pattern.viewport = lengthContext.viewports.last
        pattern.childElements = try parseGraphicsElements(e.children)
        return pattern
    }
}

private extension XMLParser.Scanner {

    mutating func scanViewBoxCoordinate() throws -> DOM.Coordinate {
        let coordinate = try scanCoordinate()
        _ = try? scanCharacter(matchingAny: .viewBoxSeparator)
        return coordinate
    }
}

private extension Foundation.CharacterSet {

    static let viewBoxSeparator = Foundation.CharacterSet(charactersIn: ",")
}

package extension XMLParser {

    /// `[defer] <align> [meet|slice]`. Never throws: an invalid value is dropped so the
    /// element uses the initial value `xMidYMid meet`, rather than failing the document.
    func parsePreserveAspectRatio(_ data: String?) -> DOM.PreserveAspectRatio? {
        guard let data else { return nil }
        var tokens = data.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }).map(
            String.init
        )
        if tokens.first == "defer" { tokens.removeFirst() }
        guard (1...2).contains(tokens.count) else { return nil }

        let align: DOM.PreserveAspectRatio.Align
        switch tokens[0] {
        case "none": align = .none
        case "xMinYMin": align = .xMinYMin
        case "xMidYMin": align = .xMidYMin
        case "xMaxYMin": align = .xMaxYMin
        case "xMinYMid": align = .xMinYMid
        case "xMidYMid": align = .xMidYMid
        case "xMaxYMid": align = .xMaxYMid
        case "xMinYMax": align = .xMinYMax
        case "xMidYMax": align = .xMidYMax
        case "xMaxYMax": align = .xMaxYMax
        default: return nil
        }

        var meetOrSlice = DOM.PreserveAspectRatio.MeetOrSlice.meet
        if tokens.count == 2 {
            switch tokens[1] {
            case "meet": meetOrSlice = .meet
            case "slice": meetOrSlice = .slice
            default: return nil
            }
        }
        return DOM.PreserveAspectRatio(align: align, meetOrSlice: meetOrSlice)
    }
}
