// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

extension XML {
    /// Some XML readers can expand internal entities before their delegate is called. Inspect the prolog
    /// before giving Foundation the bytes. Ordinary SVG PUBLIC/SYSTEM identifiers are allowed, with fetching
    /// disabled separately on the parser. Don't match declarations inside comments, CDATA or XML text.
    enum Prolog {
        static func allows(_ data: Data) -> Bool {
            let prefix = data.prefix(4)
            let encoding: String.Encoding
            if prefix.starts(with: [0, 0, 0xFE, 0xFF]) || prefix.starts(with: [0, 0, 0, 0x3C]) {
                encoding = .utf32BigEndian
            } else if prefix.starts(with: [0xFF, 0xFE, 0, 0]) || prefix.starts(with: [0x3C, 0, 0, 0]) {
                encoding = .utf32LittleEndian
            } else if prefix.starts(with: [0xFE, 0xFF]) || prefix.starts(with: [0, 0x3C]) {
                encoding = .utf16BigEndian
            } else if prefix.starts(with: [0xFF, 0xFE]) || prefix.starts(with: [0x3C, 0]) {
                encoding = .utf16LittleEndian
            } else {
                // The common path only looks at a few bytes and doesn't copy the source.
                return data.withUnsafeBytes { allowsASCII($0) }
            }
            guard let string = String(data: data, encoding: encoding) else { return false }
            return allowsASCII(string.utf8)
        }

        private static func allowsASCII<Bytes: Collection>(_ bytes: Bytes) -> Bool where Bytes.Element == UInt8 {
            var rest = bytes[...]
            if rest.starts(with: [0xEF, 0xBB, 0xBF]) { rest = rest.dropFirst(3) }
            while !rest.isEmpty {
                guard !Task.isCancelled else { return false }
                rest = rest.drop(while: { $0 == 32 || $0 == 9 || $0 == 10 || $0 == 13 })
                guard rest.first == UInt8(ascii: "<") else { return false }
                if rest.starts(with: "<?".utf8) || rest.starts(with: "<!--".utf8) {
                    let isPI = rest.starts(with: "<?".utf8)
                    let end = isPI ? "?>" : "-->"
                    rest = rest.dropFirst(isPI ? 2 : 4)
                    while !rest.isEmpty && !rest.starts(with: end.utf8) { rest = rest.dropFirst() }
                    rest = rest.dropFirst(end.utf8.count)
                } else if rest.starts(with: "<!DOCTYPE".utf8) {
                    var quote: UInt8?
                    while let c = rest.first {
                        rest = rest.dropFirst()
                        if let q = quote {
                            if c == q { quote = nil }
                        } else if c == 34 || c == 39 {
                            quote = c
                        } else if c == UInt8(ascii: "[") {
                            return false
                        } else if c == UInt8(ascii: ">") {
                            break
                        }
                    }
                } else {
                    return !rest.starts(with: "<!".utf8)
                }
            }
            return false
        }
    }
}
