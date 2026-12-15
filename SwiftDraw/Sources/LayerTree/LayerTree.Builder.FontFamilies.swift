// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension LayerTree {
    /// Share the immutable range table between runs of the same declaration.
    /// Checking a style boundary must never walk thousands of intervals.
    final class FontCoverage: Hashable, Sendable {
        let range: DOM.FontFace.UnicodeRange

        init?(_ range: DOM.FontFace.UnicodeRange) {
            guard !range.isUnrestricted else { return nil }
            self.range = range
        }

        static func == (lhs: FontCoverage, rhs: FontCoverage) -> Bool { lhs === rhs }
        func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
    }
}

extension LayerTree.Builder {
    /// CSS Fonts 4 §5.1. Fold case without locale tailoring or normalization. String keys would
    /// implicitly identify canonically equivalent spellings. Keep folded bytes and document order.
    struct FontFaceIndex: Sendable {
        struct Entry: Sendable {
            let index: Int
            let face: DOM.FontFace
            let coverage: LayerTree.FontCoverage?
        }

        private var families: [Data: [Entry]] = [:]
        private(set) var hasSubsets = false

        init(_ styles: [DOM.StyleSheet]) {
            var index = 0
            for style in styles {
                for face in style.fonts {
                    guard SVGResourceBudget.spend(128 + face.family.utf8.count) else { return }
                    let coverage = LayerTree.FontCoverage(face.unicodeRange)
                    if coverage != nil { hasSubsets = true }
                    families[Self.key(face.family), default: []].append(
                        Entry(index: index, face: face, coverage: coverage)
                    )
                    index += 1
                }
            }
        }

        func faces(for family: String) -> [Entry] {
            guard !families.isEmpty else { return [] }
            return families[Self.key(family)] ?? []
        }

        private static func key(_ name: String) -> Data {
            Data(name.folding(options: .caseInsensitive, locale: nil).utf8)
        }
    }

    /// A conservative inventory for a whole SVG text section or XHTML label.
    /// Include the space used for font metrics and precomposed equivalents
    /// before excluding declarations from source loading. Keep a stable
    /// cascade across shaping, paint boundaries and glyph placement.
    struct FontUsage {
        private let scalars: Set<Unicode.Scalar>

        init(_ text: String) {
            var scalars: Set<Unicode.Scalar> = [" "]
            for character in text {
                if Task.isCancelled { break }
                scalars.formUnion(character.unicodeScalars)
                if let composed = Self.composedScalar(for: character) {
                    scalars.insert(composed)
                }
            }
            self.scalars = scalars
        }

        func needs(_ coverage: LayerTree.FontCoverage) -> Bool {
            guard SVGResourceBudget.spend(4 * scalars.count) else { return false }
            return scalars.contains(where: coverage.range.contains)
        }

        /// The longest canonical decomposition of a single scalar has four
        /// scalars. Avoid normalizing arbitrary strings of combining marks.
        static func composedScalar(for character: Character) -> Unicode.Scalar? {
            guard (2...4).contains(character.unicodeScalars.count) else { return nil }
            let normalized = String(character).precomposedStringWithCanonicalMapping.unicodeScalars
            return normalized.count == 1 ? normalized.first : nil
        }
    }

    /// Charge before hashing a label cache key, folding a name or allocating the flattened list.
    /// The line setup charge already covers an ordinary family name. Charge the excess
    /// for longer identifiers, even when they come from an inherited style.
    static func admitFamilies(_ families: [DOM.FontFamily]) -> Bool {
        guard !families.isEmpty else { return true }
        if families.count > 1, !SVGResourceBudget.spend(128 * (families.count - 1)) { return false }
        for case .name(let name) in families {
            let length = name.utf8.count
            if length > 64, !SVGResourceBudget.spend(length - 64) { return false }
        }
        return true
    }
}
