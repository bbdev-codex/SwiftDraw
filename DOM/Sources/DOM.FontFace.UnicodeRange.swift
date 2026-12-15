// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

package extension DOM.FontFace {
    /// CSS Fonts 4 §4.5. The actual character map further restricts this set.
    struct UnicodeRange: Hashable, Sendable {
        static let all = Self(intervals: [0...0x10FFFF])
        let intervals: [ClosedRange<UInt32>]

        package var isUnrestricted: Bool { self == .all }

        package func contains(_ scalar: Unicode.Scalar) -> Bool {
            var low = 0
            var high = intervals.count
            while low < high {
                let index = (low + high) / 2
                let interval = intervals[index]
                if scalar.value < interval.lowerBound {
                    high = index
                } else if scalar.value > interval.upperBound {
                    low = index + 1
                } else {
                    return true
                }
            }
            return false
        }
    }
}

extension DOM.FontFace.UnicodeRange {
    /// CSS Syntax 3 §4.3.14. Consume only ASCII digits and trailing wildcards.
    /// Reject an invalid list as a whole, including ranges past U+10FFFF.
    init?(_ descriptor: String) {
        guard SVGResourceBudget.spend(1 + descriptor.utf8.count / 4) else { return nil }
        var input = descriptor.utf8[...]

        func consume(_ token: Unicode.Scalar) -> Bool {
            guard input.first == UInt8(ascii: token) else { return false }
            input.removeFirst()
            return true
        }

        func whitespace() {
            while let byte = input.first, byte == 32 || byte == 9 || byte == 10 || byte == 12 || byte == 13 {
                input.removeFirst()
            }
        }

        func hex() -> (UInt32, Int) {
            let digits = input.prefix(6).prefix { (48...57).contains($0) || (97...102).contains($0 | 32) }
            input.removeFirst(digits.count)
            return (UInt32(String(decoding: digits, as: UTF8.self), radix: 16) ?? 0, digits.count)
        }

        // Charge before growing the list. Bound the sort even for standalone DOM parsing.
        let limit = (SVGResourceBudget.current?.limits ?? .default).maxWork / 128
        var ranges = [ClosedRange<UInt32>]()
        repeat {
            whitespace()
            guard SVGResourceBudget.spend(128), ranges.count < limit,
                consume("U") || consume("u"), consume("+")
            else { return nil }
            var (lower, count) = hex()
            var upper = lower
            if input.first == UInt8(ascii: "?") {
                while count < 6, consume("?") {
                    lower *= 16
                    upper = upper * 16 + 15
                    count += 1
                }
            } else {
                guard count > 0 else { return nil }
                if consume("-") {
                    (upper, count) = hex()
                    guard count > 0 else { return nil }
                }
            }
            guard lower <= upper, upper <= 0x10FFFF else { return nil }
            ranges.append(lower...upper)
            whitespace()
        } while consume(",")
        guard input.isEmpty else { return nil }

        // One sort and a linear merge keep descending or overlapping input cheap.
        ranges.sort { $0.lowerBound < $1.lowerBound }
        var merged = [ClosedRange<UInt32>]()
        for next in ranges {
            if let last = merged.last, next.lowerBound <= last.upperBound + 1 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, next.upperBound)
            } else {
                merged.append(next)
            }
        }
        self.intervals = merged
    }
}
