// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension LayerTree.Builder {
    /// CSS Fonts 4 §5.1. Fold case without locale tailoring or normalization. String keys would
    /// implicitly identify canonically equivalent spellings. Keep folded bytes and document order.
    struct FontFaceIndex: Sendable {
        struct Entry: Sendable {
            let index: Int
            let face: DOM.FontFace
        }

        private var families: [Data: [Entry]] = [:]

        init(_ styles: [DOM.StyleSheet]) {
            var index = 0
            for style in styles {
                for face in style.fonts {
                    guard SVGResourceBudget.spend(128 + face.family.utf8.count) else { return }
                    families[Self.key(face.family), default: []].append(Entry(index: index, face: face))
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
