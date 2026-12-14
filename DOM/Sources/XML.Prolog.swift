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
                return data.withUnsafeBytes { allowsASCII($0.bindMemory(to: UInt8.self)) }
            }
            guard var string = String(data: data, encoding: encoding) else { return false }
            return string.withUTF8 { allowsASCII($0) }
        }

        private static func allowsASCII(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
            var offset = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
            // The SAX parser has no callbacks for a long comment or processing instruction. Charge
            // the prolog scan in chunks, giving cancelled tasks a chance to stop before parsing.
            var charged = 0
            func canContinue() -> Bool {
                guard offset - charged >= 4096 else { return true }
                charged = offset
                return SVGResourceBudget.spend()
            }

            while offset < bytes.count {
                guard canContinue() else { return false }
                let byte = bytes[offset]
                if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                    offset += 1
                    continue
                }
                guard byte == UInt8(ascii: "<") else { return false }
                let rest = bytes[offset...]
                if rest.starts(with: "<?".utf8) || rest.starts(with: "<!--".utf8) {
                    let isPI = rest.starts(with: "<?".utf8)
                    let end = isPI ? "?>" : "-->"
                    let first = isPI ? UInt8(ascii: "?") : UInt8(ascii: "-")
                    offset += isPI ? 2 : 4
                    while offset < bytes.count {
                        guard canContinue() else { return false }
                        if bytes[offset] == first, bytes[offset...].starts(with: end.utf8) {
                            offset += end.utf8.count
                            break
                        }
                        offset += 1
                    }
                } else if rest.starts(with: "<!DOCTYPE".utf8) {
                    var quote: UInt8?
                    while offset < bytes.count {
                        guard canContinue() else { return false }
                        let c = bytes[offset]
                        offset += 1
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
