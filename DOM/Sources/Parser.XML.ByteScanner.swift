// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

package extension XMLParser {

    /// Reads path data, point lists and CSS values from UTF-8, visiting each byte once.
    ///
    /// `Foundation.Scanner` finds the whole run of matching characters before the first one can be
    /// taken, so a long run of `Z` or `,` took quadratic time. It also bridges a string for each token.
    final class ByteScanner {

        let bytes: [UInt8]
        var index = 0

        package init(string: String) {
            self.bytes = Array(string.utf8)
        }

        package var isAtEnd: Bool {
            skipWhitespace()
            return index == bytes.count
        }

        /// Takes the next character when it belongs to `set`.
        package func scan(first set: ASCIISet) -> UnicodeScalar? {
            skipWhitespace()
            guard index < bytes.count, set.contains(bytes[index]) else { return nil }
            defer { index += 1 }
            return UnicodeScalar(bytes[index])
        }

        /// An arc flag is a single digit and needs no separator (SVG 2 §9.3.9). Words are also accepted.
        package func scanBool() throws -> Bool {
            skipWhitespace()
            if scanWord("0") || scanWord("false") { return false }
            if scanWord("1") || scanWord("true") { return true }
            throw Error.invalid
        }

        package func scanCoordinate() throws -> DOM.Coordinate {
            skipWhitespace()
            let start = index
            guard let value = scanNumber(), DOM.Coordinate(value).isFinite else {
                index = start
                throw Error.invalid
            }
            return DOM.Coordinate(value)
        }
    }

    /// A set of ASCII characters that can be tested without decoding UTF-8.
    struct ASCIISet: Sendable {

        private let low: UInt64
        private let high: UInt64

        package init(_ characters: String) {
            var low: UInt64 = 0
            var high: UInt64 = 0
            for byte in characters.utf8 {
                precondition(byte < 128)
                if byte < 64 { low |= 1 << byte } else { high |= 1 << (byte - 64) }
            }
            self.low = low
            self.high = high
        }

        package func contains(_ byte: UInt8) -> Bool {
            byte < 64 ? low >> byte & 1 == 1 : byte < 128 && high >> (byte - 64) & 1 == 1
        }

        /// The white space of the path grammar.
        static let whitespace = ASCIISet(" \t\n\r\u{C}")
    }
}

extension XMLParser.ByteScanner {

    func skipWhitespace() {
        while index < bytes.count, XMLParser.ASCIISet.whitespace.contains(bytes[index]) { index += 1 }
    }

    private func scanWord(_ word: String) -> Bool {
        let word = word.utf8
        guard bytes.count - index >= word.count,
            zip(bytes[index...], word).allSatisfy({ $0 | 0x20 == $1 || $0 == $1 })
        else { return false }
        index += word.count
        return true
    }

    /// The digit at `position`, if there is one.
    private func digit(at position: Int) -> UInt8? {
        guard position < bytes.count else { return nil }
        let value = bytes[position] &- UInt8(ascii: "0")
        return value < 10 ? value : nil
    }

    /// `[+-]? (digits [. digits*]? | . digits) ([eE] [+-]? digits)?`
    func scanNumber() -> Double? {
        var position = index
        let isNegative = position < bytes.count && bytes[position] == UInt8(ascii: "-")
        if isNegative || position < bytes.count && bytes[position] == UInt8(ascii: "+") { position += 1 }

        let first = position
        var significand: UInt64 = 0
        var exponent = 0
        var isExact = true
        func take(_ digit: UInt8, scale: Int) {
            if significand < 1 << 59 {
                significand = significand * 10 + UInt64(digit)
                exponent += scale
            } else {
                // keep the magnitude; the digits are read again below
                isExact = isExact && digit == 0
                exponent += scale + 1
            }
        }
        while let digit = digit(at: position) {
            take(digit, scale: 0)
            position += 1
        }
        var hasDigits = position > first
        if position < bytes.count, bytes[position] == UInt8(ascii: "."), hasDigits || digit(at: position + 1) != nil {
            position += 1
            while let digit = digit(at: position) {
                take(digit, scale: -1)
                position += 1
                hasDigits = true
            }
        }
        guard hasDigits else { return nil }
        let last = position

        // an `e` without digits belongs to a unit such as `em`
        var power = 0
        if position < bytes.count, bytes[position] | 0x20 == UInt8(ascii: "e") {
            var next = position + 1
            let isSmall = next < bytes.count && bytes[next] == UInt8(ascii: "-")
            if isSmall || next < bytes.count && bytes[next] == UInt8(ascii: "+") { next += 1 }
            while let digit = digit(at: next) {
                power = min(100_000, power * 10 + Int(digit))
                next += 1
                position = next
            }
            if isSmall { power = -power }
        }
        index = position
        guard significand > 0 else { return isNegative ? -0.0 : 0 }

        exponent += power
        let magnitude: Double
        if isExact, significand <= 1 << 53, abs(exponent) < Self.powersOfTen.count {
            // both operands are exact, so the one operation rounds correctly
            let scale = Self.powersOfTen[abs(exponent)]
            magnitude = exponent < 0 ? Double(significand) / scale : Double(significand) * scale
        } else {
            let digits = String(decoding: bytes[first..<last], as: UTF8.self)
            magnitude = Double("0\(digits)0e\(power - (digits.contains(".") ? 0 : 1))") ?? .infinity
        }
        return isNegative ? -magnitude : magnitude
    }

    private static let powersOfTen: [Double] = [
        1, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11,
        1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
    ]
}
