// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

package extension DOM.StyleSheet {

    /// The two ends of `@keyframes`. What lies between them is never drawn.
    struct Keyframes {
        var name: String
        var from = [XMLParser.CSSDeclaration]()
        var to = [XMLParser.CSSDeclaration]()

        /// `rules` are the rules inside the block, with selectors such as `from` and `50%, to`.
        init(name: String, rules: [(prelude: String, declarations: [XMLParser.CSSDeclaration])]) {
            self.name = name
            for rule in rules {
                // `!important` is an error here (CSS Animations 1 §3)
                let declarations = rule.declarations.filter { !$0.important }
                for selector in rule.prelude.lowercased().split(separator: ",") {
                    switch selector.trimmingCharacters(in: .whitespacesAndNewlines) {
                    case "from", "0%": self.from += declarations
                    case "to", "100%": self.to += declarations
                    default: break
                    }
                }
            }
        }
    }
}

/// The `animation` properties of one element, as far as they decide what remains once every animation is over.
///
/// A card often starts its text with `opacity: 0` and fades it in. A picture shows the end of such an animation,
/// when its fill mode keeps that end. One that repeats forever or leaves nothing behind is not applied.
struct SettledAnimations {

    private var names = [String]()
    private var iterations = [Double]()
    private var directions = [String]()
    private var fillModes = [String]()
    private var playStates = [String]()

    /// Declarations in ascending order of the cascade
    init(_ declarations: [XMLParser.CSSDeclaration]) {
        for declaration in declarations {
            let property = Self.longhand(declaration.name)
            let items = DOM.StyleSheet.ComplexSelector.splitTopLevel(declaration.value, separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let keywords = items.map { $0.lowercased() }
            switch property {
            case "animation": self.applyShorthand(items)
            case "animation-name": self.names = items.map(Self.unquoted)
            case "animation-iteration-count": self.iterations = keywords.map { Self.iterations($0) ?? 1 }
            case "animation-direction": self.directions = keywords
            case "animation-fill-mode": self.fillModes = keywords
            case "animation-play-state": self.playStates = keywords
            default: break
            }
        }
    }

    static func isProperty(_ name: String) -> Bool {
        longhand(name).hasPrefix("animation")
    }

    private static func longhand(_ name: String) -> String {
        name.hasPrefix("-webkit-animation") ? String(name.dropFirst("-webkit-".count)) : name
    }

    private static func unquoted(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    private static func iterations(_ keyword: String) -> Double? {
        if keyword == "infinite" { return .infinity }
        return Double(keyword).flatMap { $0 >= 0 ? $0 : nil }
    }

    private mutating func applyShorthand(_ items: [String]) {
        self.names = []
        self.iterations = []
        self.directions = []
        self.fillModes = []
        self.playStates = []
        for item in items {
            var name = "none", count = 1.0, direction = "normal", fillMode = "none", playState = "running"
            let words = String(item.map { $0.isWhitespace ? " " : $0 })
            for word in DOM.StyleSheet.ComplexSelector.splitTopLevel(words, separator: " ") where !word.isEmpty {
                let keyword = word.lowercased()
                switch keyword {
                case "normal", "reverse", "alternate", "alternate-reverse": direction = keyword
                case "none", "forwards", "backwards", "both": fillMode = keyword
                case "running", "paused": playState = keyword
                case "ease", "ease-in", "ease-out", "ease-in-out", "linear", "step-start", "step-end": break
                default:
                    if let value = Self.iterations(keyword) {
                        count = value
                    } else if !keyword.contains("("), !Self.isTime(keyword) {
                        name = Self.unquoted(word)
                    }
                }
            }
            self.names.append(name)
            self.iterations.append(count)
            self.directions.append(direction)
            self.fillModes.append(fillMode)
            self.playStates.append(playState)
        }
    }

    private static func isTime(_ keyword: String) -> Bool {
        let number = keyword.hasSuffix("ms") ? keyword.dropLast(2) : keyword.hasSuffix("s") ? keyword.dropLast() : ""
        return Double(number) != nil
    }

    /// The keyframe each animation ends on, in the order in which they apply
    func declarations(in keyframes: [String: DOM.StyleSheet.Keyframes]) -> [XMLParser.CSSDeclaration] {
        names.indices.flatMap { index -> [XMLParser.CSSDeclaration] in
            guard let keyframes = keyframes[names[index]] else { return [] }
            // a shorter list repeats
            func value<T>(_ list: [T], initial: T) -> T { list.isEmpty ? initial : list[index % list.count] }
            let count = value(iterations, initial: 1)
            guard count.isFinite, count == count.rounded(), value(playStates, initial: "") != "paused",
                ["forwards", "both"].contains(value(fillModes, initial: ""))
            else { return [] }
            // the last of an odd number of iterations runs like the first; none at all never leaves the start
            let isOdd = count.truncatingRemainder(dividingBy: 2) == 1
            let isForward =
                switch value(directions, initial: "normal") {
                case "reverse": count == 0
                case "alternate": isOdd
                case "alternate-reverse": !isOdd
                default: count != 0
                }
            let last = isForward ? keyframes.to : keyframes.from
            // Every name of a long list can refer to the same long keyframe.
            return SVGResourceBudget.spend(8 + 8 * last.count) ? last : []
        }
    }
}
