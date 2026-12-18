// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

package extension XMLParser {

    /// One token of a CSS value (CSS Syntax 3 §4). Names and units are lowercased, since CSS compares them
    /// without case.
    enum CSSToken: Equatable {
        case space
        /// The unit is empty for a plain number, and `%` for a percentage.
        case number(Double, unit: String)
        case name(String)
        /// A name directly followed by its `(`, which is part of this token.
        case function(String)
        /// Any other ASCII character.
        case symbol(Character)
    }

    /// Takes the tokens of a colour, a `calc()` or a media query in order.
    struct CSSTokenReader {

        private var tokens: ArraySlice<CSSToken>

        /// nil for text with a quote or an escape, which those grammars do not have.
        package init?(_ text: some StringProtocol) {
            guard let tokens = Self.tokenize(String(text)) else { return nil }
            self.tokens = tokens[...]
        }

        package var isAtEnd: Bool { tokens.isEmpty }

        package var next: CSSToken? { tokens.first }

        @discardableResult
        package mutating func take() -> CSSToken? { tokens.popFirst() }

        package mutating func take(_ token: CSSToken) -> Bool {
            guard tokens.first == token else { return false }
            tokens.removeFirst()
            return true
        }

        @discardableResult
        package mutating func skipSpace() -> Bool { take(.space) }

        private static func tokenize(_ text: String) -> [CSSToken]? {
            // A token can be a single byte and takes a few words of memory.
            guard SVGResourceBudget.spend(8 + 4 * text.utf8.count) else { return nil }
            let scanner = ByteScanner(string: text)
            var tokens = [CSSToken]()
            while scanner.index < scanner.bytes.count {
                let byte = scanner.bytes[scanner.index]
                if ASCIISet.whitespace.contains(byte) {
                    scanner.skipWhitespace()
                    tokens.append(.space)
                } else if let number = scanner.scanNumber() {
                    let unit = scanner.scanByte(UInt8(ascii: "%")) ? "%" : scanner.scanName()
                    tokens.append(.number(number, unit: unit))
                } else if case let name = scanner.scanName(), !name.isEmpty {
                    tokens.append(scanner.scanByte(UInt8(ascii: "(")) ? .function(name) : .name(name))
                } else if byte < 128, byte != UInt8(ascii: "\\"), byte != UInt8(ascii: "\""), byte != UInt8(ascii: "'")
                {
                    scanner.index += 1
                    tokens.append(.symbol(Character(UnicodeScalar(byte))))
                } else {
                    return nil
                }
            }
            return tokens
        }
    }
}

private extension XMLParser.ByteScanner {

    func scanByte(_ byte: UInt8) -> Bool {
        guard index < bytes.count, bytes[index] == byte else { return false }
        index += 1
        return true
    }

    /// A CSS identifier without escapes; empty when there is none. A lone `-` is an operator.
    func scanName() -> String {
        func isNameByte(_ byte: UInt8) -> Bool {
            switch byte {
            case 45, 48...57, 65...90, 95, 97...122, 128...255: true
            default: false
            }
        }
        var end = index
        while end < bytes.count, isNameByte(bytes[end]) { end += 1 }
        guard end > index, end > index + 1 || bytes[index] != UInt8(ascii: "-") else { return "" }
        defer { index = end }
        return String(decoding: bytes[index..<end], as: UTF8.self).lowercased()
    }
}
