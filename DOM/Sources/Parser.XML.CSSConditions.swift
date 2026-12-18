// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

/// The conditions of `@media` (Media Queries 4 §3) and `@supports` (CSS Conditional Rules 3 §6).
///
/// A picture has no reader to ask and never changes, so it is drawn for a screen or a page without motion,
/// pointer or scripts. Queries are answered once, when the document is parsed.
package extension DOM.StyleSheet {

    enum Medium: String, Sendable { case screen, print }
    enum ColorScheme: String, Sendable { case light, dark }

    /// Chosen for the entire load, including embedded SVGs
    @TaskLocal static var medium: Medium = .screen
    @TaskLocal static var colorScheme: ColorScheme = .light

    /// Whether any query of a list matches. Lengths are compared with `viewport`; without one they are unknown.
    static func matchesMedia(_ list: String, viewport: XMLParser.Viewport? = nil) -> Bool {
        guard SVGResourceBudget.spend(1 + list.utf8.count / 8) else { return false }
        if list.allSatisfy(\.isWhitespace) { return true }
        var active = false
        let complete = ComplexSelector.forEachTopLevel(list, separator: ",", separatorWork: 16) { query in
            guard !active else { return }
            active = Condition(query).flatMap { matchesQuery($0, viewport: viewport) } ?? false
        }
        return complete && active
    }

    /// `[not | only]? <type> [and <condition>]?`, or a condition alone
    private static func matchesQuery(_ condition: Condition, viewport: XMLParser.Viewport?) -> Bool? {
        let test = { (text: String) in MediaFeature(text)?.evaluate(in: viewport) }
        var items = condition.items[...]
        guard case .word(let first)? = items.first,
            items.count == 1 || first != "not" || items.dropFirst().first?.isWord == true
        else { return condition.evaluate(test) }

        var negated = false
        if items.count > 1, first == "not" || first == "only" {
            negated = first == "not"
            items.removeFirst()
        }
        guard case .word(let type)? = items.popFirst(), !["not", "only", "and", "or", "layer"].contains(type) else {
            return nil
        }
        var result: Bool? = type == "all" || type == medium.rawValue
        if !items.isEmpty {
            guard items.popFirst() == .word("and"), !items.contains(.word("or")) else { return nil }
            result = Condition.both(result, Condition(items: Array(items)).evaluate(test))
        }
        return negated ? result.map(!) : result
    }

    /// Whether this renderer reads the declaration or selector. An unknown test is false, not unknown.
    static func supports(_ text: String, parser: XMLParser) -> Bool {
        guard SVGResourceBudget.spend(1 + text.utf8.count / 8) else { return false }
        return Condition(text[...])?.evaluate { test in
            if test.lowercased().hasPrefix("selector("), test.last == ")" {
                return ComplexSelector.parse(String(test.dropFirst(9).dropLast()))?.isSupported == true
            }
            return parser.supports(declaration: test)
        } ?? false
    }
}

/// Tests in parentheses joined with `not`, `and` and `or`. A test or result that is unknown is nil.
private struct Condition {

    enum Item: Equatable {
        case word(String)
        /// the text between parentheses, or a whole function such as `selector(a > b)`
        case test(String)

        var isWord: Bool {
            if case .word = self { true } else { false }
        }
    }

    var items: [Item]

    init(items: [Item]) {
        self.items = items
    }

    /// nil when parentheses are not balanced
    init?(_ text: Substring) {
        var items = [Item]()
        var rest = text
        while let next = rest.firstIndex(where: { !$0.isWhitespace }) {
            rest = rest[next...]
            let end = rest.firstIndex { $0.isWhitespace || $0 == "(" } ?? rest.endIndex
            let word = rest[..<end]
            guard end < rest.endIndex, rest[end] == "(" else {
                items.append(.word(word.lowercased()))
                rest = rest[end...]
                continue
            }
            var depth = 0
            var quote: Character?
            let close = rest.indices[end...].first { index in
                let c = rest[index]
                if let open = quote {
                    if c == open { quote = nil }
                } else if c == "\"" || c == "'" {
                    quote = c
                } else if c == "(" {
                    depth += 1
                } else if c == ")" {
                    depth -= 1
                }
                return depth == 0
            }
            guard let close, SVGResourceBudget.spend(64) else { return nil }
            let after = rest.index(after: close)
            items.append(.test(String(word.isEmpty ? rest[rest.index(after: end)..<close] : rest[..<after])))
            rest = rest[after...]
        }
        self.init(items: items)
    }

    static func both(_ a: Bool?, _ b: Bool?) -> Bool? {
        a == false || b == false ? false : a == nil || b == nil ? nil : true
    }

    func evaluate(depth: Int = 0, _ test: (String) -> Bool?) -> Bool? {
        guard depth < 16 else { return nil }
        func value(_ item: Item) -> Bool? {
            guard case .test(let text) = item else { return nil }
            // `((a) and (b))`, `(not (a))` and `(selector(a))` are conditions in parentheses
            let inner = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let isNested = inner.hasPrefix("(") || inner.lowercased().hasPrefix("not")
            if isNested, let condition = Condition(inner[...]), condition.items.contains(where: { !$0.isWord }) {
                return condition.evaluate(depth: depth + 1, test)
            }
            return test(inner)
        }
        if items.first == .word("not") {
            return items.count == 2 ? value(items[1]).map(!) : nil
        }
        guard let first = items.first, items.count % 2 == 1 else { return nil }
        var result = value(first)
        guard items.count > 1 else { return result }
        guard case .word(let joint) = items[1], joint == "and" || joint == "or" else { return nil }
        for index in stride(from: 1, to: items.count, by: 2) {
            guard items[index] == .word(joint) else { return nil }
            let next = value(items[index + 1])
            result =
                joint == "and"
                ? Self.both(result, next)
                : Self.both(result.map(!), next.map(!)).map(!)
        }
        return result
    }
}

/// `color`, `min-width: 400px`, `width >= 400px` or `400px < width <= 900px`
private struct MediaFeature {

    private enum Comparison { case less, lessOrEqual, equal, greaterOrEqual, greater }

    private var name: String
    private var tests = [(Comparison, [XMLParser.CSSToken])]()

    init?(_ text: String) {
        guard var reader = XMLParser.CSSTokenReader(text) else { return nil }
        // a value, or the name, between the comparisons
        var parts: [[XMLParser.CSSToken]] = [[]]
        var comparisons = [Comparison]()
        var isPlain = false
        while let token = reader.take() {
            switch token {
            case .space: continue
            case .symbol(":") where parts.count == 1:
                isPlain = true
                comparisons.append(.equal)
                parts.append([])
            case .symbol("<"):
                comparisons.append(reader.take(.symbol("=")) ? .lessOrEqual : .less)
                parts.append([])
            case .symbol(">"):
                comparisons.append(reader.take(.symbol("=")) ? .greaterOrEqual : .greater)
                parts.append([])
            case .symbol("="):
                comparisons.append(.equal)
                parts.append([])
            default:
                parts[parts.count - 1].append(token)
            }
        }
        guard let place = parts.firstIndex(where: { $0.count == 1 && Self.name(in: $0) != nil }),
            let name = Self.name(in: parts[place]), parts.count <= 3, place < 2, !isPlain || parts.count == 2
        else { return nil }
        self.name = name
        for (index, part) in parts.enumerated() where index != place {
            let comparison = comparisons[min(index, place)]
            tests.append((index < place ? Self.mirrored(comparison) : comparison, part))
        }
        if isPlain, name.hasPrefix("min-") || name.hasPrefix("max-") {
            self.name = String(name.dropFirst(4))
            tests[0].0 = name.hasPrefix("min-") ? .greaterOrEqual : .lessOrEqual
        }
    }

    private static func name(in tokens: [XMLParser.CSSToken]) -> String? {
        if case .name(let name)? = tokens.first { name } else { nil }
    }

    private static func mirrored(_ comparison: Comparison) -> Comparison {
        switch comparison {
        case .less: .greater
        case .lessOrEqual: .greaterOrEqual
        case .equal: .equal
        case .greaterOrEqual: .lessOrEqual
        case .greater: .less
        }
    }

    /// nil for an unknown feature or value
    func evaluate(in viewport: XMLParser.Viewport?) -> Bool? {
        switch name {
        case "width", "device-width": return compare(viewport?.width, with: Self.length)
        case "height", "device-height": return compare(viewport?.height, with: Self.length)
        case "aspect-ratio", "device-aspect-ratio":
            guard let viewport, viewport.height > 0 else { return nil }
            return compare(viewport.width / viewport.height, with: Self.ratio)
        case "orientation":
            guard let viewport else { return nil }
            return has(viewport.height >= viewport.width ? ["portrait"] : ["landscape"])
        case "prefers-color-scheme": return has([DOM.StyleSheet.colorScheme.rawValue])
        case "prefers-reduced-motion": return has(["reduce"])
        case "prefers-contrast", "prefers-reduced-data", "prefers-reduced-transparency":
            return has(["no-preference"], isOff: true)
        case "color-gamut": return has(["srgb", "p3"])
        case "any-hover", "any-pointer", "forced-colors", "hover", "inverted-colors", "pointer", "scripting":
            return has(["none"], isOff: true)
        case "color": return compare(8, with: Self.number)
        case "color-index", "grid", "monochrome": return compare(0, with: Self.number)
        default: return nil
        }
    }

    /// The feature alone asks whether it is something other than `none` or `no-preference`.
    private func has(_ values: [String], isOff: Bool = false) -> Bool? {
        guard let (comparison, tokens) = tests.first else { return !isOff }
        guard tests.count == 1, comparison == .equal, tokens.count == 1, let value = Self.name(in: tokens) else {
            return nil
        }
        return values.contains(value)
    }

    /// The feature alone asks whether it is not zero.
    private func compare(_ actual: DOM.Float?, with parse: ([XMLParser.CSSToken]) -> DOM.Float?) -> Bool? {
        guard let actual else { return nil }
        guard !tests.isEmpty else { return actual != 0 }
        for (comparison, tokens) in tests {
            guard let value = parse(tokens) else { return nil }
            let matches =
                switch comparison {
                case .less: actual < value
                case .lessOrEqual: actual <= value
                case .equal: actual == value
                case .greaterOrEqual: actual >= value
                case .greater: actual > value
                }
            guard matches else { return false }
        }
        return true
    }

    private static func number(_ tokens: [XMLParser.CSSToken]) -> DOM.Float? {
        guard case .number(let value, "")? = tokens.first, tokens.count == 1 else { return nil }
        return DOM.Float(value)
    }

    private static func ratio(_ tokens: [XMLParser.CSSToken]) -> DOM.Float? {
        guard tokens.count == 3, tokens[1] == .symbol("/") else { return number(tokens) }
        guard let width = number([tokens[0]]), let height = number([tokens[2]]), height > 0 else { return nil }
        return width / height
    }

    /// `em` is the initial font size here, whatever the document sets (Media Queries 4 §1.3).
    private static func length(_ tokens: [XMLParser.CSSToken]) -> DOM.Float? {
        guard case .number(let value, let unit)? = tokens.first, tokens.count == 1 else { return nil }
        switch unit {
        case "": return value == 0 ? 0 : nil
        case "em", "rem": return DOM.Float(value) * DOM.FontSize.initial
        case "ex", "ch": return DOM.Float(value) * DOM.FontSize.initial / 2
        default:
            guard case .absolute(let length)? = XMLParser.parseDashLength("\(value)\(unit)") else { return nil }
            return length
        }
    }
}

extension DOM.StyleSheet.ComplexSelector {
    /// False when a part of it is read but never matches
    var isSupported: Bool {
        compounds.allSatisfy { compound in
            compound.pseudoClasses.allSatisfy { pseudo in
                switch pseudo {
                case .unsupported: false
                case .list(let list): list.selectors.allSatisfy(\.isSupported)
                default: true
                }
            }
        }
    }
}

private extension XMLParser {
    /// `property: value`
    func supports(declaration text: String) -> Bool {
        guard let declaration = Self.parseCSSDeclarations(text).first else { return false }
        if declaration.name.hasPrefix("--") { return true }
        if Self.geometryProperties.contains(declaration.name) {
            return Self.parseDashLength(declaration.value) != nil || declaration.value.lowercased() == "auto"
        }
        let longhands = Self.expandingShorthands([declaration], includingLineHeight: true)
        let names = Set(longhands.map { $0.name == "background" ? "background-color" : $0.name })
        guard !names.isEmpty, names.isSubset(of: Self.stylesheetProperties) else { return false }
        // any value with a variable, and every global keyword, is valid until it is computed
        if declaration.computed || CustomProperties.usesVariables(declaration.value) { return true }
        var unread = DOM.PresentationAttributes()
        unread.resetInvalidProperties(names, using: parsePresentationAttributes(longhands))
        return unread.resets.isEmpty
    }
}
