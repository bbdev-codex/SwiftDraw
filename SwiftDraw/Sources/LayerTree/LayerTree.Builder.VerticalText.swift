// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
#if canImport(CoreText)
import CoreText
#endif

extension LayerTree.Builder {
    /// CSS Writing Modes 3 §5.1.1. Some CJK faces substitute sideways Latin
    /// glyphs under the OpenType vrt2 feature. When CSS forces a horizontal
    /// script upright we need its horizontal shapes in vertical cells instead.
    enum GlyphFlow {
        case horizontal
        case vertical
        case uprightHorizontal

        init(_ character: Character, orientation: DOM.TextOrientation) {
            if orientation == .sideways {
                self = .horizontal
            } else if LayerTree.Builder.prefersVerticalForm(character) {
                self = .vertical
            } else {
                self = orientation == .upright ? .uprightHorizontal : .horizontal
            }
        }
    }

    /// CSS Writing Modes 3 §5.1. Use the platform's Unicode Vertical_Orientation
    /// database on the first scalar of each grapheme cluster. Core Text can then
    /// substitute a vertical variant, e.g. for Japanese corner brackets.
    private static let uprightCharacters = try? NSRegularExpression(
        pattern: #"[\p{Vertical_Orientation=U}\p{Vertical_Orientation=Tu}\p{Vertical_Orientation=Tr}]"#
    )

    private static func prefersVerticalForm(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first, first.value >= 0xA0 else { return false }
        if let uprightCharacters {
            let scalar = String(first)
            let range = NSRange(location: 0, length: scalar.utf16.count)
            return uprightCharacters.firstMatch(in: scalar, options: .anchored, range: range) != nil
        }
        // Older Foundation versions may have no Unicode Vertical_Orientation property.
        switch first.value {
        case 0x1100...0x11FF, 0x2E80...0xA4CF, 0xAC00...0xD7FF, 0xF900...0xFAFF,
            0xFE10...0xFE1F, 0xFE30...0xFE4F, 0xFF01...0xFF60, 0x1F000...0x1FAFF,
            0x20000...0x3FFFD:
            return true
        default: return first.properties.isEmojiPresentation
        }
    }

    struct VerticalMetrics: Equatable {
        let ascent: LayerTree.Float
        let advance: LayerTree.Float
    }

    #if canImport(CoreText)
    /// Preserve the entire grapheme's horizontal shaping, including its mark
    /// attachments. Giving each mark its own vertical advance separates the
    /// accent from its base in some Core Text fallback fonts.
    static func orientHorizontalClustersUpright(
        _ clusters: inout [ShapedCharacter],
        with attributes: LayerTree.TextAttributes
    ) {
        let font = CGProvider.createFont(for: attributes)
        let synthesized = synthesizedVerticalMetrics(font: font.font, attributes: attributes)
        var lastName: String?
        var lastSlot: Int?
        var face = font.font
        for index in clusters.indices {
            guard let first = clusters[index].glyphs.first else { continue }
            let metrics: VerticalMetrics
            if let synthesized {
                metrics = synthesized
            } else {
                if lastName != first.fontName || lastSlot != first.fontSlot {
                    lastName = first.fontName
                    lastSlot = first.fontSlot
                    face = font.face(named: first.fontName, index: first.fontSlot)
                }
                var glyph = CGGlyph(first.glyph)
                var translation = CGSize.zero
                var advance = CGSize.zero
                CTFontGetVerticalTranslationsForGlyphs(face, &glyph, &translation, 1)
                CTFontGetAdvancesForGlyphs(face, .vertical, &glyph, &advance, 1)
                metrics = .init(ascent: LayerTree.Float(-translation.height), advance: LayerTree.Float(advance.width))
            }
            let center = clusters[index].advance / 2
            for glyph in clusters[index].glyphs.indices {
                let offset = clusters[index].glyphs[glyph].offset
                clusters[index].glyphs[glyph].uprightOrigin = .init(metrics.ascent + offset.y, center - offset.x)
                clusters[index].glyphs[glyph].offset = .zero
            }
            clusters[index].advance = metrics.advance
        }
    }

    /// CSS Writing Modes 3 §6.1. If the requested face provides vertical metrics,
    /// keep the shaper's positioning. Otherwise synthesize the column's cell from its
    /// ascent and descent so fallback fonts share the same line rhythm.
    static func synthesizedVerticalMetrics(
        font: CTFont,
        attributes: LayerTree.TextAttributes
    ) -> VerticalMetrics? {
        guard CTFontCopyTable(font, CTFontTableTag(kCTFontTableVhea), []) == nil else { return nil }
        let ascent = browserAscent(of: font, attributes: attributes)
        let advance = ascent + LayerTree.Float(CTFontGetDescent(font))
        guard advance.isFinite, advance > 0 else { return nil }
        return VerticalMetrics(ascent: ascent, advance: advance)
    }

    /// In vertical writing the default alignment is the central baseline. Sideways
    /// letters keep their native horizontal metrics and upright glyphs are centered
    /// on the same column by their font's vertical origins.
    static func verticalBaseline(
        font: CTFont,
        attributes: LayerTree.TextAttributes,
        shifts: [BaselineShiftEntry]
    ) -> (offset: LayerTree.Float, center: LayerTree.Float) {
        let ascent = browserAscent(of: font, attributes: attributes)
        let descent = LayerTree.Float(CTFontGetDescent(font))
        let center = (ascent - descent) / 2
        let dy = makeBaselineOffset(with: attributes, shifts: shifts, face: font, verticalAscent: ascent)
        return (dy, center)
    }
    #endif
}
