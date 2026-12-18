// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

extension XMLParser {

    /// `calc()`, `min()`, `max()` and `clamp()` (CSS Values 4 §10).
    enum CSSMath {

        private static let functions: Set<String> = ["calc", "-webkit-calc", "min", "max", "clamp"]

        /// Only looks at bytes, since a value can be a font of several megabytes.
        static func isUsed(in value: String) -> Bool {
            let bytes = value.utf8
            var rest = bytes[...]
            while let open = rest.firstIndex(of: UInt8(ascii: "(")) {
                let name = String(decoding: bytes[..<open].suffix(5), as: UTF8.self).lowercased()
                if ["calc", "min", "max", "clamp"].contains(where: name.hasSuffix) { return true }
                rest = rest[bytes.index(after: open)...]
            }
            return false
        }

        /// Writes the result of each function in place of it, at any depth of other functions, so that the readers
        /// of properties see a plain value. A sum of unlike units, such as `calc(100% - 10px)`, stays as it is for
        /// `evaluate(_:resolve:)`. So does an invalid one, which makes the property invalid.
        static func simplify(_ value: String) -> String {
            guard isUsed(in: value) else { return value }
            var result = ""
            var rest = value[...]
            for (open, close) in closedParentheses(in: value) where open >= rest.startIndex {
                let name = rest[..<open].reversed().prefix { $0.isLetter || $0 == "-" }.reversed()
                let function = String(name).lowercased()
                let end = value.index(after: close)
                if functions.contains(function) {
                    let text = function + value[open..<end]
                    result += rest[..<open].dropLast(name.count)
                    result += sum(text).flatMap(\.text) ?? text
                } else if function == "url" {
                    result += rest[..<end]
                } else {
                    continue
                }
                rest = value[end...]
            }
            return result + rest
        }

        /// Each pair in the order of their opening ones. One pass finds them all, as a value can be nothing but these.
        private static func closedParentheses(
            in value: String
        ) -> [(open: String.Index, close: String.Index)] {
            var pairs = [(open: String.Index, close: String.Index?)]()
            var pending = [Int]()
            let bytes = value.utf8
            for index in bytes.indices {
                if bytes[index] == UInt8(ascii: "(") {
                    guard SVGResourceBudget.spend(1) else { return [] }
                    pending.append(pairs.count)
                    pairs.append((index, nil))
                } else if bytes[index] == UInt8(ascii: ")"), let pair = pending.popLast() {
                    pairs[pair].close = index
                }
            }
            return pairs.compactMap { pair in pair.close.map { (pair.open, $0) } }
        }

        /// The value of one function. `resolve` gives each number with a unit in a common unit.
        static func evaluate(_ value: String, resolve: @escaping (Double, String) -> Double?) -> Double? {
            guard let sum = sum(value, resolve: resolve), let (unit, result) = sum.terms.first, unit != "deg" else {
                return nil
            }
            return result
        }

        /// Whether the value is one valid function with a length or a percentage as its result
        static func isLength(_ value: String) -> Bool {
            evaluate(value) { number, unit in parseDashLength("1\(unit)").map { _ in number } } != nil
        }

        private static func sum(_ value: String, resolve: ((Double, String) -> Double?)? = nil) -> Sum? {
            guard let reader = CSSTokenReader(value.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
            var calculation = Calculation(reader: reader, resolve: resolve)
            guard let sum = calculation.value(depth: 0), calculation.reader.isAtEnd else { return nil }
            return sum.terms.values.allSatisfy(\.isFinite) ? sum : nil
        }
    }
}

/// What is left of an expression: the factor of each unit, where a plain number has an empty unit
private struct Sum {
    var terms: [String: Double]

    var number: Double? { terms.count == 1 ? terms[""] : nil }

    var text: String? {
        // a term of zero does not need its unit resolved
        let used = terms.filter { $0.value != 0 }
        guard used.count < 2, let (unit, value) = used.first ?? terms.first else { return nil }
        return "\(value)\(unit)"
    }

    func scaled(by factor: Double) -> Sum {
        Sum(terms: terms.mapValues { $0 * factor })
    }

    /// nil when a number or an angle meets another type
    func adding(_ other: Sum, sign: Double) -> Sum? {
        func type(_ sum: Sum) -> String? { sum.terms.keys.first { $0.isEmpty || $0 == "deg" } }
        guard type(self) == type(other) else { return nil }
        return Sum(terms: terms.merging(other.terms.mapValues { $0 * sign }, uniquingKeysWith: +))
    }
}

private struct Calculation {
    var reader: XMLParser.CSSTokenReader
    let resolve: ((Double, String) -> Double?)?

    /// `<product> [ [ '+' | '-' ] <product> ]*`, where the operators need space around them
    private mutating func sum(depth: Int) -> Sum? {
        reader.skipSpace()
        guard var result = product(depth: depth) else { return nil }
        while reader.skipSpace(), reader.next == .symbol("+") || reader.next == .symbol("-") {
            let sign: Double = reader.take() == .symbol("-") ? -1 : 1
            guard reader.skipSpace(), let next = product(depth: depth), let total = result.adding(next, sign: sign)
            else { return nil }
            result = total
        }
        return result
    }

    private mutating func product(depth: Int) -> Sum? {
        guard var result = value(depth: depth) else { return nil }
        while true {
            // space before another operator belongs to the sum
            let before = reader
            reader.skipSpace()
            if reader.take(.symbol("*")) {
                reader.skipSpace()
                guard let next = value(depth: depth) else { return nil }
                if let factor = next.number {
                    result = result.scaled(by: factor)
                } else if let factor = result.number {
                    result = next.scaled(by: factor)
                } else {
                    return nil
                }
            } else if reader.take(.symbol("/")) {
                reader.skipSpace()
                guard let divisor = value(depth: depth)?.number, divisor != 0 else { return nil }
                result = result.scaled(by: 1 / divisor)
            } else {
                reader = before
                return result
            }
        }
    }

    mutating func value(depth: Int) -> Sum? {
        guard depth < 32 else { return nil }
        switch reader.take() {
        case .number(let number, let unit)?:
            return term(number, unit)
        case .symbol("(")?, .function("calc")?, .function("-webkit-calc")?:
            guard let result = sum(depth: depth + 1) else { return nil }
            reader.skipSpace()
            return reader.take(.symbol(")")) ? result : nil
        case .function("min")?:
            return arguments(depth: depth).flatMap { Self.extreme(of: $0, sign: 1) }
        case .function("max")?:
            return arguments(depth: depth).flatMap { Self.extreme(of: $0, sign: -1) }
        case .function("clamp")?:
            guard let values = arguments(depth: depth), values.count == 3,
                let upper = Self.extreme(of: [values[1], values[2]], sign: 1)
            else { return nil }
            return Self.extreme(of: [values[0], upper], sign: -1)
        default:
            return nil
        }
    }

    private mutating func arguments(depth: Int) -> [Sum]? {
        var values = [Sum]()
        repeat {
            guard let value = sum(depth: depth + 1) else { return nil }
            values.append(value)
            reader.skipSpace()
        } while reader.take(.symbol(","))
        return reader.take(.symbol(")")) ? values : nil
    }

    /// The least of some values, or the greatest with a `sign` of -1. They need a common unit.
    private static func extreme(of values: [Sum], sign: Double) -> Sum? {
        guard let unit = values[0].terms.keys.first else { return nil }
        let numbers = values.compactMap { $0.terms.count == 1 ? $0.terms[unit] : nil }
        guard numbers.count == values.count, let least = numbers.map({ $0 * sign }).min() else { return nil }
        return Sum(terms: [unit: least * sign])
    }

    /// Absolute lengths and angles are converted here; `resolve`, when there is one, has the rest.
    private func term(_ number: Double, _ unit: String) -> Sum? {
        switch unit {
        case "": return Sum(terms: ["": number])
        case "deg": return Sum(terms: ["deg": number])
        case "grad": return Sum(terms: ["deg": number * 0.9])
        case "rad": return Sum(terms: ["deg": number * 180 / .pi])
        case "turn": return Sum(terms: ["deg": number * 360])
        default:
            if let resolve { return resolve(number, unit).map { Sum(terms: ["px": $0]) } }
            var scanner = XMLParser.Scanner(text: unit)
            if let absolute = scanner.scanUnit(), scanner.isEOF, absolute != .em, absolute != .ex {
                return Sum(terms: ["px": number.apply(unit: absolute)])
            }
            return Sum(terms: [unit: number])
        }
    }
}
