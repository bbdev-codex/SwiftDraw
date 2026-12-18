//
//  DOM.StyleSheet.Selector.swift
//  SwiftDraw
//
//  Added by Misoservices for the Backdrop fork of SwiftDraw (altered source version).
//  Copyright 2026 Misoservices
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

package extension DOM.StyleSheet {

    // One selector of a rule, kept in source order with its declarations.
    struct Rule {
        package var selector: ComplexSelector
        package var attributes: DOM.PresentationAttributes
        package var importantAttributes: DOM.PresentationAttributes
        var labelDeclarations = [XMLParser.CSSDeclaration]()
        // SwiftDraw fork change. These declarations need the matching element's
        // custom properties or its own geometry context to determine a value.
        var variables = [XMLParser.CSSDeclaration]()
        var computed = [XMLParser.CSSDeclaration]()
        var geometry = [XMLParser.CSSDeclaration]()
        var animations = [XMLParser.CSSDeclaration]()

        package init(
            selector: ComplexSelector,
            attributes: DOM.PresentationAttributes,
            importantAttributes: DOM.PresentationAttributes = DOM.PresentationAttributes()
        ) {
            self.selector = selector
            self.attributes = attributes
            self.importantAttributes = importantAttributes
        }
    }

    // Selectors Level 3: compound selectors joined by combinators, matched right to left.
    struct ComplexSelector: Hashable {
        package var compounds: [Compound]
        // combinators[i] joins compounds[i] and compounds[i + 1]
        package var combinators: [Combinator]

        package enum Combinator: Hashable {
            case descendant
            case child
            case adjacentSibling
            case generalSibling
        }

        package struct Compound: Hashable {
            // nil is the universal selector
            package var element: String?
            package var ids: [String] = []
            package var classes: [String] = []
            package var attributes: [AttributeMatch] = []
            package var pseudoClasses: [PseudoClass] = []
        }

        package struct AttributeMatch: Hashable {
            package var name: String
            package var match: Operator?
            package var value: String
            package var caseInsensitive: Bool

            package enum Operator: String, Hashable {
                case equals = "="
                case includes = "~="
                case dashMatch = "|="
                case prefix = "^="
                case suffix = "$="
                case substring = "*="
            }
        }

        package enum PseudoClass: Hashable {
            case firstChild
            case lastChild
            case onlyChild
            case root
            // SwiftDraw fork change. Selectors Level 4 §4 and §13.
            case empty
            case onlyOfType
            case nth(Nth)
            case list(List)
            // valid syntax that never matches a static document (:hover, ::before…)
            case unsupported(String)

            var specificity: Specificity {
                guard case .list(let list) = self else { return Specificity(a: 0, b: 1, c: 0) }
                guard list.role != .where else { return Specificity(a: 0, b: 0, c: 0) }
                return list.selectors.map(\.specificity).max() ?? Specificity(a: 0, b: 0, c: 0)
            }
        }

        /// `:nth-child(an+b)` and its variants. Positions count from one.
        package struct Nth: Hashable {
            package var step: Int
            package var offset: Int
            package var fromEnd = false
            package var ofType = false

            func matches(_ position: Int) -> Bool {
                let distance = position - offset
                return step == 0 ? distance == 0 : distance % step == 0 && distance / step >= 0
            }
        }

        /// The selectors inside `:is()`, `:where()` or `:not()`
        package struct List: Hashable {
            package enum Role: String, Hashable { case `is`, `where`, not }
            package var role: Role
            package var selectors: [ComplexSelector]
            /// where the matcher keeps these selectors, after those of the rules
            fileprivate(set) var first = 0
        }

        // (ids, classes + attributes + pseudo-classes, types) — Selectors Level 4 §17
        package var specificity: Specificity {
            var s = Specificity(a: 0, b: 0, c: 0)
            for c in compounds {
                s.a += c.ids.count
                s.b += c.classes.count + c.attributes.count
                s.c += c.element == nil ? 0 : 1
                for pseudo in c.pseudoClasses.map(\.specificity) {
                    s.a += pseudo.a
                    s.b += pseudo.b
                    s.c += pseudo.c
                }
            }
            return s
        }

        // The upstream selector model, when this selector is one of its three forms.
        package var simple: Selector? {
            guard compounds.count == 1 else { return nil }
            let c = compounds[0]
            guard c.attributes.isEmpty, c.pseudoClasses.isEmpty else { return nil }
            switch (c.element, c.ids.count, c.classes.count) {
            case (let name?, 0, 0): return .element(name)
            case (nil, 1, 0): return .id(c.ids[0])
            case (nil, 0, 1): return .class(c.classes[0])
            default: return nil
            }
        }
    }

    struct Specificity: Comparable {
        package var a: Int
        package var b: Int
        package var c: Int

        package static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.a, lhs.b, lhs.c) < (rhs.a, rhs.b, rhs.c)
        }
    }

    // The declarations of every matching rule, already sorted by specificity then source order.
    struct Matched {
        package var attributes = DOM.PresentationAttributes()
        package var importantAttributes = DOM.PresentationAttributes()

        package init(
            attributes: DOM.PresentationAttributes = DOM.PresentationAttributes(),
            importantAttributes: DOM.PresentationAttributes = DOM.PresentationAttributes()
        ) {
            self.attributes = attributes
            self.importantAttributes = importantAttributes
        }
    }
}

// MARK: - Parsing

package extension DOM.StyleSheet.ComplexSelector {

    // Parses a selector list (`a, b > c`). Returns nil when any selector is malformed:
    // CSS drops the whole rule then (Selectors Level 3 §5).
    // A `forgiving` list, as in `:is()`, leaves out those selectors instead (Level 4 §18.1).
    static func parseList(_ text: String, depth: Int = 0, forgiving: Bool = false) -> [Self]? {
        let parts = splitTopLevel(text, separator: ",")
        var result = [Self]()
        for part in parts {
            guard let selector = parse(part, depth: depth) else {
                if forgiving { continue }
                return nil
            }
            result.append(selector)
        }
        return result.isEmpty && !forgiving ? nil : result
    }

    static func parse(_ text: String, depth: Int = 0) -> Self? {
        // SwiftDraw fork change. Account for the selector scanner's Character storage before allocation.
        guard SVGResourceBudget.spend(32 + 4 * text.utf8.count), depth < 8 else { return nil }
        var s = SelectorScanner(text, depth: depth)
        var compounds = [Compound]()
        var combinators = [Combinator]()

        s.skipWhitespace()
        while !s.isEOF {
            if !compounds.isEmpty {
                let hadSpace = s.skipWhitespace()
                guard !s.isEOF else { break }
                if let c = s.scanCombinator() {
                    combinators.append(c)
                    s.skipWhitespace()
                } else if hadSpace {
                    combinators.append(.descendant)
                } else {
                    return nil
                }
            }
            guard SVGResourceBudget.allows(.selectorDepth, compounds.count + 1),
                compounds.count < 32,
                let compound = s.scanCompound()
            else { return nil }
            compounds.append(compound)
        }

        guard !compounds.isEmpty, combinators.count == compounds.count - 1 else { return nil }
        return Self(compounds: compounds, combinators: combinators)
    }

    // Split only between complete CSS components, keeping braces inside property values.
    static func splitTopLevel(_ text: String, separator: Character) -> [String] {
        var parts = [String]()
        let complete = forEachTopLevel(text, separator: separator, separatorWork: 64) { parts.append(String($0)) }
        return complete ? parts : []
    }

    // SwiftDraw fork change. The attribute dictionary can consume slices directly. Only
    // callers retaining a separate string for every component pay for that extra storage.
    static func forEachTopLevel(
        _ text: String,
        separator: Character,
        separatorWork: Int,
        _ body: (Substring) -> Void
    ) -> Bool {
        var start = text.startIndex
        var depth = 0
        var quote: Character?
        var escaped = false
        for index in text.indices {
            let ch = text[index]
            if escaped {
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if let q = quote {
                // an unescaped newline ends a string (CSS Syntax §4.3.5, bad-string)
                if ch == q || ch.isNewline { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == "(" || ch == "[" || ch == "{" {
                depth += 1
            } else if ch == ")" || ch == "]" || ch == "}" {
                depth = max(0, depth - 1)
            } else if ch == separator && depth == 0 {
                guard SVGResourceBudget.spend(separatorWork) else { return false }
                body(text[start..<index])
                start = text.index(after: index)
            }
        }
        body(text[start...])
        return true
    }
}

private struct SelectorScanner {
    let chars: [Character]
    let depth: Int
    var index = 0

    init(_ text: String, depth: Int = 0) {
        self.chars = Array(text)
        self.depth = depth
    }

    var isEOF: Bool { index >= chars.count }
    var current: Character? { isEOF ? nil : chars[index] }

    @discardableResult
    mutating func skipWhitespace() -> Bool {
        let start = index
        while let c = current, c.isWhitespace { index += 1 }
        return index > start
    }

    mutating func scan(_ c: Character) -> Bool {
        guard current == c else { return false }
        index += 1
        return true
    }

    mutating func scanCombinator() -> DOM.StyleSheet.ComplexSelector.Combinator? {
        if scan(">") { return .child }
        if scan("+") { return .adjacentSibling }
        if scan("~") { return .generalSibling }
        return nil
    }

    static func isSFSymbolLayerClass(_ name: String) -> Bool {
        name.hasPrefix("hierarchical-") || name.hasPrefix("monochrome-") || name.hasPrefix("multicolor-")
    }

    static func isNameCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "-" || c == "_" || !c.isASCII
    }

    /// SwiftDraw fork change. What follows a backslash: up to six hexadecimal digits, with the space that
    /// ends them, or any other character as itself (CSS Syntax 3 §4.3.7).
    mutating func scanEscape() -> Character? {
        guard let first = current else { return nil }
        var code: UInt32 = 0
        var digits = 0
        while digits < 6, let c = current, c.isASCII, let value = c.hexDigitValue {
            code = code * 16 + UInt32(value)
            digits += 1
            index += 1
        }
        guard digits > 0 else {
            index += 1
            return first
        }
        if current?.isWhitespace == true { index += 1 }
        return Character(code == 0 ? "\u{FFFD}" : UnicodeScalar(code) ?? "\u{FFFD}")
    }

    // CSS identifier; `\:` and other escapes yield the escaped character.
    mutating func scanIdentifier() -> String? {
        var name = ""
        while let c = current {
            if c == "\\" {
                index += 1
                guard let escaped = scanEscape() else { return nil }
                name.append(escaped)
            } else if Self.isNameCharacter(c) {
                name.append(c)
                index += 1
            } else {
                break
            }
        }
        return name.isEmpty ? nil : name
    }

    mutating func scanCompound() -> DOM.StyleSheet.ComplexSelector.Compound? {
        var compound = DOM.StyleSheet.ComplexSelector.Compound()
        var scannedAny = false

        if scan("*") {
            scannedAny = true
        } else if let name = scanIdentifier() {
            compound.element = name
            scannedAny = true
        }
        // namespace prefixes (`svg|rect`) are not supported: drop the rule
        if current == "|" { return nil }

        while let c = current {
            switch c {
            case ".":
                index += 1
                guard var name = scanIdentifier() else { return nil }
                // SF Symbol layer classes (`.hierarchical-0:secondary`, `.multicolor-0:systemYellowColor`)
                // carry their annotation after a colon: it is part of the class name, not a pseudo-class
                if Self.isSFSymbolLayerClass(name), current == ":" {
                    let start = index
                    index += 1
                    // `:not(` and other functional pseudo-classes are not annotations
                    if let annotation = scanIdentifier(), current != "(" {
                        name += ":" + annotation
                    } else {
                        index = start
                    }
                }
                compound.classes.append(name)
            case "#":
                index += 1
                guard let name = scanIdentifier() else { return nil }
                compound.ids.append(name)
            case "[":
                index += 1
                guard let match = scanAttribute() else { return nil }
                compound.attributes.append(match)
            case ":":
                index += 1
                guard let pseudo = scanPseudoClass() else { return nil }
                compound.pseudoClasses.append(pseudo)
            default:
                return scannedAny ? compound : nil
            }
            scannedAny = true
        }
        return scannedAny ? compound : nil
    }

    mutating func scanAttribute() -> DOM.StyleSheet.ComplexSelector.AttributeMatch? {
        skipWhitespace()
        guard let name = scanIdentifier() else { return nil }
        skipWhitespace()
        if scan("]") {
            return .init(name: name, match: nil, value: "", caseInsensitive: false)
        }

        var op: DOM.StyleSheet.ComplexSelector.AttributeMatch.Operator?
        if scan("=") {
            op = .equals
        } else if let c = current, "~|^$*".contains(c) {
            index += 1
            guard scan("=") else { return nil }
            op = .init(rawValue: "\(c)=")
        }
        guard let op else { return nil }

        skipWhitespace()
        let value: String
        if let q = current, q == "\"" || q == "'" {
            index += 1
            var v = ""
            while let c = current, c != q {
                index += 1
                if c == "\\" {
                    guard let escaped = scanEscape() else { return nil }
                    v.append(escaped)
                } else {
                    v.append(c)
                }
            }
            guard scan(q) else { return nil }
            value = v
        } else {
            guard let v = scanIdentifier() else { return nil }
            value = v
        }
        skipWhitespace()
        var caseInsensitive = false
        if current == "i" || current == "I" {
            caseInsensitive = true
            index += 1
            skipWhitespace()
        } else if current == "s" || current == "S" {
            index += 1
            skipWhitespace()
        }
        guard scan("]") else { return nil }
        return .init(name: name, match: op, value: value, caseInsensitive: caseInsensitive)
    }

    mutating func scanPseudoClass() -> DOM.StyleSheet.ComplexSelector.PseudoClass? {
        let isElement = scan(":")
        guard let name = scanIdentifier() else { return nil }
        if scan("(") {
            let start = index
            var depth = 1
            while let c = current, depth > 0 {
                if c == "(" { depth += 1 }
                if c == ")" { depth -= 1 }
                index += 1
            }
            guard depth == 0 else { return nil }
            return isElement ? .unsupported("::\(name)") : functional(name, String(chars[start..<index - 1]))
        }
        guard !isElement else { return .unsupported("::\(name)") }
        switch name.lowercased() {
        case "first-child": return .firstChild
        case "last-child": return .lastChild
        case "only-child": return .onlyChild
        case "root": return .root
        case "empty": return .empty
        case "first-of-type": return .nth(.init(step: 0, offset: 1, ofType: true))
        case "last-of-type": return .nth(.init(step: 0, offset: 1, fromEnd: true, ofType: true))
        case "only-of-type": return .onlyOfType
        default: return .unsupported(name)
        }
    }

    /// SwiftDraw fork change. nil when the argument makes the whole selector invalid.
    private func functional(_ name: String, _ argument: String) -> DOM.StyleSheet.ComplexSelector.PseudoClass? {
        typealias Selector = DOM.StyleSheet.ComplexSelector
        let name = name.lowercased()
        switch name {
        case "is", "where", "not":
            guard let role = Selector.List.Role(rawValue: name),
                let selectors = Selector.parseList(argument, depth: depth + 1, forgiving: role != .not)
            else { return nil }
            return .list(.init(role: role, selectors: selectors))
        case "nth-child", "nth-last-child", "nth-of-type", "nth-last-of-type":
            // `of <selector>` is not supported
            guard var nth = Self.nth(argument) else { return .unsupported(name) }
            nth.fromEnd = name.hasPrefix("nth-last")
            nth.ofType = name.hasSuffix("of-type")
            return .nth(nth)
        default:
            return .unsupported(name)
        }
    }

    /// `odd`, `even`, `3`, `2n+1`, `-n + 3` (CSS Syntax 3 §6)
    private static func nth(_ text: String) -> DOM.StyleSheet.ComplexSelector.Nth? {
        let text = text.filter { !$0.isWhitespace }.lowercased()
        if text == "odd" { return .init(step: 2, offset: 1) }
        if text == "even" { return .init(step: 2, offset: 0) }
        // 32 bits keep the arithmetic of a match from overflowing
        guard let n = text.firstIndex(of: "n") else {
            return Int32(text).map { .init(step: 0, offset: Int($0)) }
        }
        let step: Int32? =
            switch text[..<n] {
            case "", "+": 1
            case "-": -1
            default: Int32(text[..<n])
            }
        let rest = text[text.index(after: n)...]
        guard let step, let offset = rest.isEmpty ? 0 : Int32(rest) else { return nil }
        return .init(step: Int(step), offset: Int(offset))
    }
}

// MARK: - Matching

package extension DOM.StyleSheet {

    // Matches stylesheet rules against the XML tree they were parsed with,
    // so combinators and structural pseudo-classes see every element (Selectors Level 3 §6.6.5, §8).
    // Rules are bucketed by their rightmost compound, and combinator results are memoized,
    // so descendant and `~` chains stay linear in the size of the document.
    final class Matcher {
        /// One for each rule, then those inside their `:is()`, `:where()` and `:not()`
        private var selectors: [ComplexSelector]
        private let specificities: [Specificity]
        private let root: XML.Element
        private let rules: [Rule]
        private let definesProperties: Bool
        private let hasGeometry: Bool
        private let keyframes: [String: Keyframes]

        private let work = XMLParser.CustomProperties.Work()
        private var scopes = [ObjectIdentifier: XMLParser.CustomProperties]()
        private var computed = [Int: ComputedRule]()
        private var matchesByElement = [ObjectIdentifier: [Int]]()

        private var byID = [String: [Int]]()
        private var byClass = [String: [Int]]()
        private var byType = [String: [Int]]()
        private var universal = [Int]()

        private var parents = [ObjectIdentifier: XML.Element]()
        private var siblingIndex = [ObjectIdentifier: Int]()
        private var typePosition = [ObjectIdentifier: (index: Int, count: Int)]()
        private var classTokens = [ObjectIdentifier: Set<String>]()
        private var memo = [MemoKey: Bool]()

        // compound selector tests, memo hits and ancestor / sibling walk steps, for performance tests
        package private(set) var evaluations = 0

        private struct MemoKey: Hashable {
            var rule: Int
            var compound: Int
            var kind: Kind
            var element: ObjectIdentifier
        }

        private enum Kind: Hashable {
            case element  // the selector up to `compound` matches the element
            case anyAncestor  // … matches one of the element's ancestors
            case anyPrevious  // … matches one of the element's previous siblings
        }

        package init(sheets: [DOM.StyleSheet], root: XML.Element) {
            self.root = root
            self.rules = sheets.flatMap(\.rules)
            self.selectors = rules.map(\.selector)
            self.specificities = selectors.map(\.specificity)
            self.definesProperties = rules.contains { !$0.variables.isEmpty }
            self.hasGeometry = rules.contains { !$0.geometry.isEmpty }
            self.keyframes = Dictionary(sheets.flatMap(\.keyframes).map { ($0.name, $0) }) { $1 }
            guard !rules.isEmpty || root.containsLabels else { return }
            self.indexSelectors()
            self.indexElements(root)
            var next = 0
            while next < selectors.count {
                self.numberNestedSelectors(of: next)
                next += 1
            }
        }

        private func numberNestedSelectors(of index: Int) {
            for (i, compound) in selectors[index].compounds.enumerated() {
                for (j, pseudo) in compound.pseudoClasses.enumerated() {
                    guard case .list(var list) = pseudo else { continue }
                    list.first = selectors.count
                    selectors.append(contentsOf: list.selectors)
                    selectors[index].compounds[i].pseudoClasses[j] = .list(list)
                }
            }
        }

        private func indexSelectors() {
            for (index, selector) in selectors.enumerated() {
                let key = selector.compounds[selector.compounds.count - 1]
                if let id = key.ids.first {
                    Self.append(index, for: id, to: &byID)
                } else if let name = key.classes.first {
                    Self.append(index, for: name, to: &byClass)
                } else if let element = key.element {
                    Self.append(index, for: element, to: &byType)
                } else {
                    universal.append(index)
                }
            }
        }

        /// Out of line: inlining it three times makes the optimizer slow.
        @inline(never)
        private static func append(_ index: Int, for key: String, to buckets: inout [String: [Int]]) {
            buckets[key, default: []].append(index)
        }

        private func indexElements(_ root: XML.Element) {
            var stack = [root]
            while let e = stack.popLast() {
                for (i, child) in e.selectorChildren.enumerated() {
                    parents[ObjectIdentifier(child)] = e
                    siblingIndex[ObjectIdentifier(child)] = i
                    stack.append(child)
                }
            }
        }

        package var isEmpty: Bool { selectors.isEmpty }

        private func matching(_ element: XML.Element) -> [Int] {
            guard !selectors.isEmpty, SVGResourceBudget.spend() else { return [] }
            let key = ObjectIdentifier(element)
            let reuse = definesProperties || hasGeometry || !keyframes.isEmpty
            if reuse, let known = matchesByElement[key] {
                // A cache hit avoids matching selectors, but callers still
                // traverse this list. Many labels can share one ancestor.
                guard work.spend(known.count) else { return [] }
                return known
            }
            var candidates = universal
            candidates += byType[element.name] ?? []
            if let id = element.attributes["id"] {
                candidates += byID[id] ?? []
            }
            for name in classes(of: element) {
                candidates += byClass[name] ?? []
            }

            guard SVGResourceBudget.spend(candidates.count) else { return [] }
            let indices = Set(candidates)
                .filter { matches(rule: $0, at: selectors[$0].compounds.count - 1, element) }
                .sorted { l, r in
                    specificities[l] == specificities[r] ? l < r : specificities[l] < specificities[r]
                }
            if reuse, work.spend(32 + 8 * indices.count) { matchesByElement[key] = indices }
            return indices
        }

        func labelStyles(of element: XML.Element) -> [[XMLParser.CSSDeclaration]] {
            guard root.containsLabels else { return [] }
            return matching(element).compactMap {
                let declarations = rules[$0].labelDeclarations
                return declarations.isEmpty ? nil : declarations
            }
        }

        func geometryStyles(of element: XML.Element) -> [[XMLParser.CSSDeclaration]] {
            guard hasGeometry else { return [] }
            return matching(element).compactMap { rules[$0].geometry.isEmpty ? nil : rules[$0].geometry }
        }

        /// What the animations of an element leave in place. Their priority is just above its `style` attribute
        /// and below every important declaration (CSS Cascade 5 §6.1).
        func settledStyle(of element: XML.Element) -> [XMLParser.CSSDeclaration] {
            // `transform` is not among them, since the attribute and the property differ in their syntax
            let attributes = element.children.isEmpty ? [:] : XMLParser.settledAttributes(of: element)
            let settled = attributes.sorted { $0.key < $1.key }.compactMap { name, value -> XMLParser.CSSDeclaration? in
                guard name != "transform", XMLParser.presentationProperties.contains(name) else { return nil }
                return XMLParser.CSSDeclaration(name: name, value: value, important: false)
            }
            guard !keyframes.isEmpty else { return settled }
            var declarations = matching(element).flatMap { rules[$0].animations }
            if let style = element.attributes["style"], style.contains("animation") {
                guard work.spend(1 + style.utf8.count / 8) else { return [] }
                declarations += XMLParser.parseCSSDeclarations(XMLParser.removeCSSComments(from: style))
                    .filter { SettledAnimations.isProperty($0.name) }
            }
            guard !declarations.isEmpty else { return settled }
            let ordered = declarations.filter { !$0.important } + declarations.filter(\.important)
            let animations = SettledAnimations(substitute(ordered, for: element))
            return settled + substitute(animations.declarations(in: keyframes), for: element)
        }

        private func properties(of element: XML.Element) -> XMLParser.CustomProperties {
            if let known = scopes[ObjectIdentifier(element)] { return known }
            // With inline styles alone the parent index usually isn't needed.
            // Build it only when a declaration actually consumes a variable.
            if parents.isEmpty, element !== root { indexElements(root) }
            var ancestors = [XML.Element]()
            var current: XML.Element? = element
            var properties = XMLParser.CustomProperties()
            while let next = current {
                if let inherited = scopes[ObjectIdentifier(next)] {
                    properties = inherited
                    break
                }
                guard work.spend(48) else { return .init() }
                ancestors.append(next)
                current = parent(of: next)
            }
            while let next = ancestors.popLast() {
                var declarations = [[XMLParser.CSSDeclaration]]()
                if definesProperties {
                    for index in matching(next) where !rules[index].variables.isEmpty {
                        declarations.append(rules[index].variables)
                    }
                }
                if let style = next.attributes["style"], style.contains("--") {
                    guard work.spend(1 + style.utf8.count / 8) else { return .init() }
                    declarations.append(XMLParser.parseCSSDeclarations(XMLParser.removeCSSComments(from: style)))
                }
                properties.apply(declarations, at: next, work: work)
                scopes[ObjectIdentifier(next)] = properties
            }
            return properties
        }

        func substitute(_ value: String, for element: XML.Element) -> String? {
            guard XMLParser.CustomProperties.usesVariables(value) else { return XMLParser.CSSMath.simplify(value) }
            return properties(of: element).resolve(value, work: work)?.value.map(XMLParser.CSSMath.simplify)
        }

        func resolve(
            _ declaration: XMLParser.CSSDeclaration,
            for element: XML.Element
        ) -> XMLParser.CSSDeclaration? {
            guard XMLParser.CustomProperties.usesVariables(declaration.value) else { return declaration }
            guard let result = properties(of: element).resolve(declaration.value, work: work) else { return nil }
            var resolved = declaration
            resolved.value = result.value.map(XMLParser.CSSMath.simplify) ?? ""
            resolved.computed = result.computed
            return resolved
        }

        func substitute(
            _ declarations: [XMLParser.CSSDeclaration],
            for element: XML.Element
        )
            -> [XMLParser.CSSDeclaration]
        {
            var values = [XMLParser.CSSDeclaration]()
            for property in declarations where !property.name.hasPrefix("--") {
                guard work.spend(32 + property.name.utf8.count + property.value.utf8.count) else { return [] }
                if let resolved = resolve(property, for: element) { values.append(resolved) }
            }
            return values
        }

        // Keep at most one resolved version of each dynamic rule. The nearest
        // definition selects the property environment. Percentage letter and
        // word spacing also depend on the current SVG viewport.
        private struct ComputedRule {
            let scope: ObjectIdentifier?
            let width: DOM.Coordinate?
            let bytes: Int
            let style: Matched
        }

        private func computedStyle(_ index: Int, of element: XML.Element, using parser: XMLParser?) -> Matched? {
            let scope = properties(of: element).scope
            let width = parser?.lengthContext.viewports.last?.width
            if let known = computed[index], known.scope == scope, known.width == width {
                // Account for output amplification even on a cache hit.
                guard work.spend(known.bytes) else { return nil }
                return known.style
            }
            guard computed[index] != nil || work.spend(MemoryLayout<ComputedRule>.stride) else { return nil }
            let declarations = substitute(rules[index].computed, for: element)
            let style = (parser ?? XMLParser()).presentationStyle(declarations)
            let attributes = Matched(attributes: style.normal, importantAttributes: style.important)
            // Count the authored declarations too. A long unused fallback or
            // an invalid reference can collapse into a tiny output.
            let source = rules[index].computed.reduce(0) { $0 + $1.name.utf8.count + $1.value.utf8.count }
            let bytes = declarations.reduce(source) { $0 + $1.name.utf8.count + $1.value.utf8.count }
            computed[index] = ComputedRule(scope: scope, width: width, bytes: bytes, style: attributes)
            return attributes
        }

        package func match(_ element: XML.Element, using parser: XMLParser? = nil) -> Matched? {
            guard !selectors.isEmpty else { return nil }
            var result = Matched()
            for index in matching(element) {
                guard SVGResourceBudget.spend(8) else { return nil }
                if rules[index].computed.isEmpty {
                    result.attributes = result.attributes.applyingAttributes(rules[index].attributes)
                    result.importantAttributes = result.importantAttributes.applyingAttributes(
                        rules[index].importantAttributes
                    )
                } else {
                    guard let style = computedStyle(index, of: element, using: parser) else { return nil }
                    result.attributes = result.attributes.applyingAttributes(style.attributes)
                    result.importantAttributes = result.importantAttributes.applyingAttributes(
                        style.importantAttributes
                    )
                }
            }
            return result
        }

        private func matches(rule: Int, at i: Int, _ element: XML.Element) -> Bool {
            let selector = selectors[rule]
            let isLast = i == selector.compounds.count - 1
            // Intermediate matches retain memo entries. Charge the additional memory and traversal work.
            guard SVGResourceBudget.spend(isLast ? 2 : 24) else { return false }
            let key = MemoKey(rule: rule, compound: i, kind: .element, element: ObjectIdentifier(element))
            evaluations += 1
            if !isLast, let known = memo[key] { return known }

            let result: Bool
            if !matches(selector.compounds[i], element) {
                result = false
            } else if i == 0 {
                result = true
            } else {
                switch selector.combinators[i - 1] {
                case .child:
                    result = parent(of: element).map { matches(rule: rule, at: i - 1, $0) } ?? false
                case .descendant:
                    result = any(rule: rule, at: i - 1, from: element, kind: .anyAncestor, next: parent(of:))
                case .adjacentSibling:
                    result = previousSibling(of: element).map { matches(rule: rule, at: i - 1, $0) } ?? false
                case .generalSibling:
                    result = any(rule: rule, at: i - 1, from: element, kind: .anyPrevious, next: previousSibling(of:))
                }
            }

            if !isLast { memo[key] = result }
            return result
        }

        // Walks ancestors (or previous siblings) until one matches the selector up to `i`,
        // or until an element whose answer is already known; every element walked is memoized.
        private func any(
            rule: Int,
            at i: Int,
            from element: XML.Element,
            kind: Kind,
            next: (XML.Element) -> XML.Element?
        ) -> Bool {
            var walked = [ObjectIdentifier]()
            var current = element
            var result = false
            while let candidate = next(current) {
                guard SVGResourceBudget.spend(24) else { return false }
                evaluations += 1
                let key = MemoKey(rule: rule, compound: i, kind: kind, element: ObjectIdentifier(current))
                if let known = memo[key] {
                    result = known
                    break
                }
                walked.append(ObjectIdentifier(current))
                if matches(rule: rule, at: i, candidate) {
                    result = true
                    break
                }
                current = candidate
            }
            for id in walked {
                memo[MemoKey(rule: rule, compound: i, kind: kind, element: id)] = result
            }
            return result
        }

        func parent(of element: XML.Element) -> XML.Element? {
            parents[ObjectIdentifier(element)]
        }

        private func previousSibling(of element: XML.Element) -> XML.Element? {
            guard let p = parent(of: element),
                let i = siblingIndex[ObjectIdentifier(element)], i > 0
            else { return nil }
            return p.selectorChildren[i - 1]
        }

        private func classes(of element: XML.Element) -> Set<String> {
            let id = ObjectIdentifier(element)
            if let cached = classTokens[id] { return cached }
            let names = element.attributes["class"] ?? ""
            guard SVGResourceBudget.spend(names.utf8.count * 4) else { return [] }
            let tokens = Set(names.split(whereSeparator: \.isWhitespace).map(String.init))
            classTokens[id] = tokens
            return tokens
        }

        private func matches(_ c: ComplexSelector.Compound, _ e: XML.Element) -> Bool {
            if let name = c.element, name != e.name { return false }
            guard SVGResourceBudget.spend(c.ids.count + c.classes.count + c.attributes.count + c.pseudoClasses.count)
            else { return false }
            if !c.ids.isEmpty {
                guard let id = e.attributes["id"], c.ids.allSatisfy({ $0 == id }) else { return false }
            }
            if !c.classes.isEmpty {
                let tokens = classes(of: e)
                guard c.classes.allSatisfy(tokens.contains) else { return false }
            }
            for a in c.attributes where !matches(a, e) { return false }
            for p in c.pseudoClasses where !matches(p, e) { return false }
            return true
        }

        private func matches(_ a: ComplexSelector.AttributeMatch, _ e: XML.Element) -> Bool {
            guard var actual = e.attributes[a.name] else { return false }
            guard let op = a.match else { return true }
            var expected = a.value
            guard SVGResourceBudget.spend(1 + (actual.utf8.count + expected.utf8.count) / 8) else { return false }
            if a.caseInsensitive {
                actual = actual.lowercased()
                expected = expected.lowercased()
            }
            switch op {
            case .equals:
                return actual == expected
            case .includes:
                guard SVGResourceBudget.spend(actual.utf8.count * 4) else { return false }
                return !expected.isEmpty && actual.split(whereSeparator: \.isWhitespace).contains(Substring(expected))
            case .dashMatch:
                return actual == expected || actual.hasPrefix(expected + "-")
            case .prefix:
                return !expected.isEmpty && actual.hasPrefix(expected)
            case .suffix:
                return !expected.isEmpty && actual.hasSuffix(expected)
            case .substring:
                return !expected.isEmpty && actual.contains(expected)
            }
        }

        private func matches(_ p: ComplexSelector.PseudoClass, _ e: XML.Element) -> Bool {
            switch p {
            case .firstChild:
                return parent(of: e) != nil && siblingIndex[ObjectIdentifier(e)] == 0
            case .lastChild:
                guard let parent = parent(of: e) else { return false }
                return siblingIndex[ObjectIdentifier(e)] == parent.selectorChildren.count - 1
            case .onlyChild:
                guard let parent = parent(of: e) else { return false }
                return parent.selectorChildren.count == 1
            case .root:
                return parent(of: e) == nil
            case .empty:
                return e.selectorChildren.isEmpty && e.innerText?.isEmpty != false
            case .onlyOfType:
                return parent(of: e).map { positionOfType(e, in: $0).count == 1 } ?? false
            case .nth(let nth):
                guard let parent = parent(of: e), let index = siblingIndex[ObjectIdentifier(e)] else { return false }
                let place = nth.ofType ? positionOfType(e, in: parent) : (index, parent.selectorChildren.count)
                return nth.matches(nth.fromEnd ? place.count - place.index : place.index + 1)
            case .list(let list):
                let found = list.selectors.indices.contains {
                    matches(rule: list.first + $0, at: list.selectors[$0].compounds.count - 1, e)
                }
                return found != (list.role == .not)
            case .unsupported:
                return false
            }
        }

        /// The place of an element among its siblings of the same name. All siblings are counted at once.
        private func positionOfType(_ element: XML.Element, in parent: XML.Element) -> (index: Int, count: Int) {
            if let known = typePosition[ObjectIdentifier(element)] { return known }
            let children = parent.selectorChildren
            guard SVGResourceBudget.spend(4 * children.count) else { return (0, 1) }
            var counts = [String: Int]()
            for child in children {
                let index = counts[child.name, default: 0]
                counts[child.name] = index + 1
                typePosition[ObjectIdentifier(child)] = (index, 0)
            }
            for child in children {
                typePosition[ObjectIdentifier(child)]?.count = counts[child.name] ?? 1
            }
            return typePosition[ObjectIdentifier(element)] ?? (0, 1)
        }
    }
}
