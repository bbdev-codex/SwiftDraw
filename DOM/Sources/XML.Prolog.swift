// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

extension XML {
    /// Some XML readers can expand internal entities before their delegate is called. Inspect the prolog
    /// before giving Foundation the bytes. Ordinary SVG PUBLIC/SYSTEM identifiers are allowed, with fetching
    /// disabled separately on the parser. Don't match declarations inside comments, CDATA or XML text.
    enum Prolog {
        private enum Content {
            case plain
            case declaring(Entities)
        }

        /// The document to read: this one, or a copy with the entities of its internal DTD subset expanded.
        static func document(from data: Data) -> Data? {
            func document(in bytes: UnsafeBufferPointer<UInt8>, encoded: ([UInt8]) -> Data?) -> Data? {
                switch content(of: bytes) {
                case .plain: data
                case .declaring(let entities): entities.document(from: bytes).flatMap(encoded)
                case nil: nil
                }
            }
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
                return data.withUnsafeBytes { document(in: $0.bindMemory(to: UInt8.self)) { Data($0) } }
            }
            guard var string = String(data: data, encoding: encoding) else { return nil }
            return string.withUTF8 {
                document(in: $0) { String(decoding: $0, as: UTF8.self).data(using: encoding) }
            }
        }

        private static func content(of bytes: UnsafeBufferPointer<UInt8>) -> Content? {
            var entities: Entities?
            var offset = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
            // The SAX parser has no callbacks for a long comment or processing instruction. Charge
            // the prolog scan in chunks, giving cancelled tasks a chance to stop before parsing.
            var meter = Meter(at: 0)

            while offset < bytes.count {
                guard meter.reaches(offset) else { return nil }
                if isSpace(bytes[offset]) {
                    offset += 1
                    continue
                }
                let rest = bytes[offset...]
                if rest.starts(with: "<?".utf8) {
                    guard let end = index(after: "?>", in: bytes, from: offset + 2) else { return nil }
                    offset = end
                } else if rest.starts(with: "<!--".utf8) {
                    guard let end = index(after: "-->", in: bytes, from: offset + 4) else { return nil }
                    offset = end
                } else if rest.starts(with: "<!DOCTYPE".utf8) {
                    var quote: UInt8?
                    while offset < bytes.count {
                        guard meter.reaches(offset) else { return nil }
                        let c = bytes[offset]
                        offset += 1
                        if let q = quote {
                            if c == q { quote = nil }
                        } else if c == 34 || c == 39 {
                            quote = c
                        } else if c == UInt8(ascii: "[") {
                            guard entities == nil, let subset = Entities(in: bytes, at: offset) else { return nil }
                            entities = subset
                            offset = subset.end + 1
                        } else if c == UInt8(ascii: ">") {
                            break
                        }
                    }
                } else {
                    guard bytes[offset] == UInt8(ascii: "<"), !rest.starts(with: "<!".utf8) else { return nil }
                    return entities.map { .declaring($0) } ?? .plain
                }
            }
            return nil
        }
    }
}
