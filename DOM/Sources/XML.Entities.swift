// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

extension XML {
    /// The entities a document declares in its internal DTD subset. Older exports from Illustrator write their
    /// namespaces and shared styles this way:
    ///
    ///     <!DOCTYPE svg PUBLIC "…" "…" [ <!ENTITY ns_svg "http://www.w3.org/2000/svg"> ]>
    ///     <svg xmlns="&ns_svg;" …
    ///
    /// Foundation's reader would expand them before its delegate could count anything, so the references are
    /// replaced here, with a bound on the text they produce. The reader gets a document without any entity
    /// declaration. An external entity is never read: a reference to one stays in the text, which is an error.
    struct Entities {
        typealias Bytes = UnsafeBufferPointer<UInt8>

        /// The offset of the closing bracket.
        private(set) var end: Int
        private let start: Int
        private var values: [[UInt8]: [UInt8]] = [:]
        /// Declarations of attributes can supply a namespace, and are left for the reader.
        private var attributeLists: [Range<Int>] = []

        /// - Parameter start: the first byte after the opening bracket.
        init?(in bytes: Bytes, at start: Int) {
            self.start = start
            self.end = start
            var meter = Meter(at: start)
            while end < bytes.count, bytes[end] != UInt8(ascii: "]") {
                let first = end
                let rest = bytes[first...]
                if XML.isSpace(bytes[first]) {
                    end += 1
                } else if bytes[first] == UInt8(ascii: "%") {
                    guard let name = rest.firstIndex(of: UInt8(ascii: ";")) else { return nil }
                    end = name + 1
                } else if rest.starts(with: "<!--".utf8) {
                    guard let comment = XML.index(after: "-->", in: bytes, from: first + 4) else { return nil }
                    end = comment
                } else if rest.starts(with: "<?".utf8) {
                    guard let instruction = XML.index(after: "?>", in: bytes, from: first + 2) else { return nil }
                    end = instruction
                } else if rest.starts(with: "<!".utf8) {
                    guard let declaration = Self.endOfDeclaration(in: bytes, from: first) else { return nil }
                    end = declaration
                    if rest.starts(with: "<!ENTITY".utf8) {
                        declare(bytes[(first + 8)..<(end - 1)])
                    } else if rest.starts(with: "<!ATTLIST".utf8) {
                        attributeLists.append(first..<end)
                    }
                } else {
                    return nil
                }
                guard meter.reaches(end) else { return nil }
            }
            guard end < bytes.count else { return nil }
        }

        private static func endOfDeclaration(in bytes: Bytes, from start: Int) -> Int? {
            var quote: UInt8?
            for offset in start..<bytes.count {
                let byte = bytes[offset]
                if let open = quote {
                    if byte == open { quote = nil }
                } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                    quote = byte
                } else if byte == UInt8(ascii: ">") {
                    return offset + 1
                }
            }
            return nil
        }

        private static let predefined = Set(["amp", "lt", "gt", "quot", "apos"].map { Array($0.utf8) })

        /// `name "value"`. Parameter entities and external identifiers have a word where the value would start.
        private mutating func declare(_ text: Slice<Bytes>) {
            let word = text.drop(while: XML.isSpace).prefix { !XML.isSpace($0) }
            let name = Array(word)
            let literal = text[word.endIndex...].drop(while: XML.isSpace)
            guard let quote = literal.first, quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'"),
                let end = literal.dropFirst().firstIndex(of: quote),
                // the first declaration of a name is the one that counts
                values[name] == nil, !Self.predefined.contains(name)
            else { return }
            values[name] = Self.replacementText(of: literal[(literal.startIndex + 1)..<end])
        }

        /// References to characters are replaced where an entity is declared, so `&#38;` becomes an ampersand that
        /// can start another reference. Those outside ASCII mean the same later, in any encoding of the document.
        private static func replacementText(of literal: Slice<Bytes>) -> [UInt8] {
            var text: [UInt8] = []
            var rest = literal[...]
            while let start = rest.firstIndex(of: UInt8(ascii: "&")) {
                text += rest[..<start]
                rest = rest[start...]
                let reference = rest.prefix(8)
                if reference.starts(with: "&#".utf8), let end = reference.firstIndex(of: UInt8(ascii: ";")),
                    let byte = asciiCharacter(reference[(start + 2)..<end])
                {
                    text.append(byte)
                    rest = rest[(end + 1)...]
                } else {
                    text.append(UInt8(ascii: "&"))
                    rest = rest.dropFirst()
                }
            }
            return text + rest
        }

        private static func asciiCharacter(_ code: Slice<Bytes>) -> UInt8? {
            let digits = String(decoding: code, as: UTF8.self)
            let value = digits.hasPrefix("x") ? UInt8(digits.dropFirst(), radix: 16) : UInt8(digits)
            return value.flatMap { $0 < 128 ? $0 : nil }
        }

        // MARK: - Expansion

        /// The document without its declarations, and with every reference to them replaced.
        func document(from bytes: Bytes) -> [UInt8]? {
            var output = Output(values: values)
            output.bytes.reserveCapacity(bytes.count)
            output.bytes += bytes[..<start]
            var offset = start
            for list in attributeLists {
                output.appendLines(of: bytes[offset..<list.lowerBound])
                guard output.append(bytes[list], inside: .tag, depth: 0) else { return nil }
                offset = list.upperBound
            }
            output.appendLines(of: bytes[offset..<end])
            guard output.append(bytes[end...], inside: .text, depth: 0) else { return nil }
            return output.bytes
        }

        private struct Output {
            enum Place: Equatable {
                case text
                case tag
                case value(quote: UInt8)
            }

            let values: [[UInt8]: [UInt8]]
            private let longestName: Int
            var bytes: [UInt8] = []
            /// Counts the text of an entity each time it is read, so that nested ones cannot multiply without limit.
            private var expanded = 0

            init(values: [[UInt8]: [UInt8]]) {
                self.values = values
                self.longestName = values.keys.lazy.map(\.count).max() ?? 0
            }

            /// Keeps the line numbers in diagnostics.
            mutating func appendLines(of removed: Slice<Bytes>) {
                for byte in removed where byte == UInt8(ascii: "\n") { bytes.append(byte) }
            }

            mutating func append(_ text: Slice<Bytes>, inside start: Place, depth: Int) -> Bool {
                let source = Bytes(rebasing: text)
                guard !values.isEmpty else {
                    bytes += source
                    return true
                }
                var meter = Meter(at: 0)
                var place = start
                var copied = 0
                var offset = 0
                while offset < source.count {
                    guard meter.reaches(offset) else { return false }
                    let byte = source[offset]
                    switch (place, byte) {
                    case (.text, UInt8(ascii: "<")):
                        let rest = source[offset...]
                        if rest.starts(with: "<!--".utf8) {
                            offset = XML.index(after: "-->", in: source, from: offset + 4) ?? source.count
                        } else if rest.starts(with: "<![CDATA[".utf8) {
                            offset = XML.index(after: "]]>", in: source, from: offset + 9) ?? source.count
                        } else if rest.starts(with: "<?".utf8) {
                            offset = XML.index(after: "?>", in: source, from: offset + 2) ?? source.count
                        } else {
                            place = .tag
                            offset += 1
                        }
                    case (.tag, UInt8(ascii: ">")):
                        place = .text
                        offset += 1
                    case (.tag, UInt8(ascii: "\"")), (.tag, UInt8(ascii: "'")):
                        place = .value(quote: byte)
                        offset += 1
                    case (.value(quote: byte), _):
                        if place == start {
                            // a quotation mark out of an entity is part of the value, and does not end it
                            bytes += source[copied..<offset]
                            bytes += byte == UInt8(ascii: "'") ? "&apos;".utf8 : "&quot;".utf8
                            copied = offset + 1
                        } else {
                            place = .tag
                        }
                        offset += 1
                    case (_, UInt8(ascii: "&")):
                        let name = source[(offset + 1)...].prefix(longestName + 1)
                            .prefix { $0 != UInt8(ascii: ";") }
                        guard name.endIndex < source.count, source[name.endIndex] == UInt8(ascii: ";"),
                            let value = values[Array(name)]
                        else {
                            offset += 1
                            continue
                        }
                        bytes += source[copied..<offset]
                        guard expand(value, inside: place, depth: depth + 1) else { return false }
                        offset = name.endIndex + 1
                        copied = offset
                    default:
                        offset += 1
                    }
                }
                bytes += source[copied...]
                return true
            }

            private mutating func expand(_ value: [UInt8], inside place: Place, depth: Int) -> Bool {
                expanded += value.count + 16
                guard depth <= 16, expanded <= SVGResourceLimits.default.maxXMLBytes,
                    SVGResourceBudget.allows(.xmlBytes, expanded)
                else { return false }
                return value.withUnsafeBufferPointer { append($0[...], inside: place, depth: depth) }
            }
        }
    }

    /// Charges for text in chunks, where the reader has no callbacks. A cancelled task can stop there.
    struct Meter {
        private var charged: Int

        init(at offset: Int) {
            self.charged = offset
        }

        mutating func reaches(_ offset: Int) -> Bool {
            let chunks = (offset - charged) / 4096
            guard chunks > 0 else { return true }
            charged += chunks * 4096
            return SVGResourceBudget.spend(chunks)
        }
    }

    static func isSpace(_ byte: UInt8) -> Bool {
        byte == 32 || byte == 9 || byte == 10 || byte == 13
    }

    static func index(after mark: StaticString, in bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int? {
        let mark = UnsafeBufferPointer(start: mark.utf8Start, count: mark.utf8CodeUnitCount)
        var offset = start
        while offset + mark.count <= bytes.count {
            if bytes[offset] == mark[0], bytes[offset...].starts(with: mark) { return offset + mark.count }
            offset += 1
        }
        return nil
    }
}
