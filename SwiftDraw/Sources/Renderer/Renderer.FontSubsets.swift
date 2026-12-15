// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(CoreText)
import Foundation
import CoreText
import SwiftDrawDOM

extension CGProvider {
    /// A Core Text cascade alone cannot restrict the cmap of an in-memory font.
    /// Assign complete clusters to faces in one attributed string. Core Text can
    /// then kern, ligate, reorder and break lines across the original text.
    struct FontSubsets {
        struct Face {
            let font: CTFont
            let name: String
            let coverage: LayerTree.FontCoverage?
            let synthesis: LayerTree.FontSynthesis
        }

        let faces: [Face]
        let fallback: CTFont
        let fallbackIndex: Int?

        /// Two subsets may have identical PostScript names but different glyph indices
        /// and outlines. Keep the selection through layout. This index is local to one
        /// cascade, independent of the paragraph's font or paint style indices.
        private static let slot = NSAttributedString.Key("SwiftDrawSubsetFace")

        func index(in attributes: NSDictionary, for font: CTFont) -> Int? {
            guard let value = attributes[Self.slot.rawValue] as? NSNumber else { return nil }
            let index = value.intValue
            guard faces.indices.contains(index), faces[index].name == CTFontCopyPostScriptName(font) as String
            else { return nil }
            return index
        }

        func synthesis(in attributes: NSDictionary, for font: CTFont) -> LayerTree.FontSynthesis? {
            index(in: attributes, for: font).map { faces[$0].synthesis }
        }

        /// A join control is meaningful in cursive text and inside emoji or
        /// multi-scalar combining sequences. After a lone non-joining letter it
        /// has no glyph requirement of its own. Never drop its UTF-16 position.
        private static func baseBeforeJoinControl(_ cluster: Character) -> Unicode.Scalar? {
            let scalars = cluster.unicodeScalars
            guard scalars.count == 2, let last = scalars.last, last.properties.isJoinControl,
                let base = scalars.first, base.properties.isAlphabetic, !base.properties.isEmoji,
                !LayerTree.Builder.isCursive(cluster)
            else { return nil }
            return base
        }

        /// If a private font lacks U+200D, Core Text can replace even the
        /// preceding supported Latin letter with Helvetica. Give a trailing
        /// joiner its own attribute boundary without changing the string,
        /// script, font, direction, or the index of any following glyph.
        static func preservingLetters(in span: NSAttributedString) -> NSAttributedString {
            let text = span.string
            guard text.unicodeScalars.contains("\u{200D}") else { return span }
            var offset = 0
            var result: NSMutableAttributedString?
            let marker = NSAttributedString.Key("SwiftDrawTrailingJoinControl")
            for cluster in text {
                offset += cluster.utf16.count
                guard cluster.unicodeScalars.last == "\u{200D}", baseBeforeJoinControl(cluster) != nil else { continue }
                guard SVGResourceBudget.spend(64) else { return span }
                if result == nil { result = NSMutableAttributedString(attributedString: span) }
                result?.addAttribute(marker, value: true, range: NSRange(location: offset - 1, length: 1))
            }
            return result ?? span
        }

        func select(in source: NSAttributedString) -> NSAttributedString {
            guard source.length > 0, SVGResourceBudget.spend(source.length) else { return source }
            let result = NSMutableAttributedString(attributedString: source)
            result.beginEditing()
            defer { result.endEditing() }
            let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
            // Never make a restricted primary face the implicit fallback outside its range.
            result.addAttribute(fontKey, value: fallback, range: NSRange(location: 0, length: result.length))

            var offset = 0
            var start = 0
            let missing = faces.endIndex
            var current = missing
            func finish() -> Bool {
                guard current != missing else { return true }
                guard SVGResourceBudget.spend(64) else { return false }
                result.addAttributes(
                    [fontKey: faces[current].font, Self.slot: NSNumber(value: current)],
                    range: NSRange(location: start, length: offset - start)
                )
                return true
            }

            // Cache a bounded set of repeated letters, including misses. Never use a
            // Character as a key here. Canonical equivalence could hide range differences.
            var single = [UInt32: Int]()
            for cluster in source.string {
                let scalars = cluster.unicodeScalars
                let scalar = scalars.count == 1 ? scalars.first : Self.baseBeforeJoinControl(cluster)
                let next: Int
                if let scalar, let cached = single[scalar.value] {
                    next = cached
                } else {
                    next = match(scalar.map(Character.init) ?? cluster) ?? fallbackIndex ?? missing
                    guard SVGResourceBudget.spend(0) else { return source }
                    if let scalar, single.count < 256 { single[scalar.value] = next }
                }
                if next != current {
                    guard finish() else { return source }
                    current = next
                    start = offset
                }
                offset += cluster.utf16.count
            }
            return finish() ? result : source
        }

        /// CSS Fonts 4 §5.3. A base and its marks move together. Match the original
        /// scalars or a canonical single-scalar equivalent without changing the UTF-16
        /// text. Core Text handles platform fallback, including emoji presentation.
        private func match(_ cluster: Character) -> Int? {
            let scalars = cluster.unicodeScalars
            let count = scalars.count
            let composed = LayerTree.Builder.FontUsage.composedScalar(for: cluster)
            for (index, face) in faces.enumerated() {
                guard SVGResourceBudget.spend(8 + count * 4) else { return nil }
                func allows(_ scalar: Unicode.Scalar) -> Bool {
                    face.coverage?.range.contains(scalar) ?? true
                }
                let direct = scalars.allSatisfy(allows)
                let equivalent = composed.flatMap { allows($0) ? $0 : nil }
                guard direct || equivalent != nil else { continue }
                let characters = CTFontCopyCharacterSet(face.font)
                func mapped(_ scalar: Unicode.Scalar) -> Bool {
                    CFCharacterSetIsLongCharacterMember(characters, scalar.value)
                }
                if direct && scalars.allSatisfy(mapped) { return index }
                if let equivalent, mapped(equivalent) { return index }
            }

            // A selector is part of the original text handed to Core Text.
            // Keep the base's preferred face for a missing variant. This still
            // allows system substitution for supported text and emoji forms.
            if count == 2, let base = scalars.first, scalars.last?.properties.isVariationSelector == true {
                return match(Character(base))
            }
            return nil
        }
    }
}
#endif
