//
//  LayerTree.Builder.TextShaping.swift
//  SwiftDraw
//
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.

// SwiftDraw fork change. Track color glyphs and their positions.

import SwiftDrawDOM
import Foundation
#if canImport(CoreText)
import CoreText
#endif

// Text is laid out in Swift: the shaper only says which glyphs a string becomes in a font, where
// the font puts them (with its kerning) and which characters they come from. Spacing, per-character
// positions and anchoring are applied to those positions by the builder.
extension LayerTree.Builder {

    /// A glyph of shaped text
    struct ShapedGlyph: Equatable {
        var glyph: UInt16
        /// its origin along the line from the start of the text, kerned, y up (marks may be raised)
        var x: LayerTree.Float
        var y: LayerTree.Float = 0
        var advance: LayerTree.Float
        /// the UTF-16 offset in the text of the character it comes from
        var index: Int
        var usesColorFont = false
        var uprightOrigin: LayerTree.Point?
    }

    /// Glyphs of one face, in line order
    struct ShapedRun: Equatable {
        /// PostScript name of the face: a requested font, or one the shaper fell back to
        var fontName: String
        var fontSlot: Int?
        var glyphs: [ShapedGlyph]
        var synthesizedVerticalMetrics: VerticalMetrics?
        var rightToLeft = false
    }

    /// A glyph of a character, about the character's origin on the baseline (y down)
    struct CharacterGlyph: Equatable {
        var fontName: String
        var fontSlot: Int?
        var glyph: UInt16
        var offset: LayerTree.Point
        var uprightOrigin: LayerTree.Point?
    }

    /// A typographic character (grapheme cluster) of shaped text: its glyphs and its advance. A
    /// character drawn by the glyph of a ligature that starts earlier has none, and no advance.
    struct ShapedCharacter: Equatable {
        var advance: LayerTree.Float
        var glyphs: [CharacterGlyph]
        var usesColorFont = false
        /// The signed difference between visual and logical origins in a bidi text run.
        var visualOffset: LayerTree.Float = 0
    }

    /// Optional mapping from visual positions to logical character indices.
    /// Only reordered runs that need explicit placement allocate this storage.
    struct TextVisualOrder {
        private let indices: [Int]

        init() {
            self.indices = []
        }

        init(
            groups: [(start: Int, order: [Int])],
            characters: inout [TextCharacter],
            drawnIndices: [Int]?,
            spacings: [LayerTree.Float],
            projectedOrFitted: Bool
        ) {
            // In SVG 2, dx, dy, rotate and the character's style travel
            // together in visual order. Absolute positions start independent
            // chunks, so the x and y of the first slot stay at its leading edge.
            // A single natural run is already reordered by Core Text at draw time.
            var placed = [Int]()
            for (start, order) in groups {
                func slot(_ offset: Int) -> Int { drawnIndices?[start + offset] ?? (start + offset) }
                let first = slot(0)
                let leading = characters[first]
                let style = leading.style
                let startsChunk = start == 0 || leading.x != nil || leading.y != nil
                // Authors commonly start a line with <tspan x="..." dy="...">.
                // Its single relative offset translates the whole line. Keep the
                // origin intact, while per-character lists follow their glyphs.
                let offsetX = startsChunk && leading.singleDX
                let offsetY = startsChunk && leading.singleDY
                let positioned =
                    projectedOrFitted
                    || order.indices.contains {
                        let index = slot($0)
                        let item = characters[index]
                        return item.style !== style || (item.dx != 0 && !(index == first && offsetX))
                            || (item.dy != 0 && !(index == first && offsetY)) || item.rotate != 0
                            || spacings[index] != 0 || item.controls != nil
                    }
                if positioned {
                    if let index = order.first, index != 0 {
                        if offsetX {
                            characters[slot(index)].dx += leading.dx
                            characters[first].dx = 0
                        }
                        if offsetY {
                            characters[slot(index)].dy += leading.dy
                            characters[first].dy = 0
                        }
                    }
                    if placed.isEmpty { placed = Array(repeating: -1, count: characters.count) }
                    for (position, index) in order.enumerated() {
                        placed[slot(position)] = slot(index)
                    }
                }
            }
            self.indices = placed
        }

        subscript(position: Int) -> Int? {
            guard !indices.isEmpty, indices[position] >= 0 else { return nil }
            return indices[position]
        }

        /// textLength applies to a logical range but the gaps between its
        /// characters must be measured between consecutive visual positions.
        var positions: [Int]? {
            guard !indices.isEmpty else { return nil }
            var result = Array(indices.indices)
            for (position, index) in indices.enumerated() where index >= 0 { result[index] = position }
            return result
        }
    }

    /// The glyphs of each character of `text` (grapheme clusters, as Swift's `Character`), from the
    /// glyphs the shaper produced for it.
    static func makeShapedCharacters(_ runs: [ShapedRun], for text: String) -> [ShapedCharacter] {
        makeShapedCharacters(runs, for: Array(text))
    }

    /// The glyphs of each of `characters`, shaped as one string. The characters are taken as given:
    /// joined, two of them can merge into one grapheme (a tspan starting with a combining mark),
    /// and each still gets its own glyphs.
    static func makeShapedCharacters(
        _ runs: [ShapedRun],
        for characters: [Character],
        visualOrder: Bool = false,
        reportOrder: (([Int]) -> Void)? = nil
    ) -> [ShapedCharacter] {
        // UTF-16 offset of the start of each character
        var starts = [Int]()
        var offset = 0
        for character in characters {
            starts.append(offset)
            offset += character.utf16.count
        }
        var glyphs = Array(repeating: [(String, ShapedGlyph, Int?)](), count: starts.count)
        // Core Text gives runs and their glyphs in paint order. Keep the first
        // occurrence of each cluster, including marks or fallback glyphs spread
        // across several runs. Ordinary LTR lines need no extra array.
        let trackOrder = reportOrder != nil && runs.contains(where: \.rightToLeft)
        var order = [Int]()
        var previous = -1
        var reordered = false
        for run in runs {
            for glyph in run.glyphs {
                if glyph.index < previous { reordered = true }
                previous = glyph.index
                // the last character starting at or before the glyph's index
                var lower = 0, upper = starts.count
                while upper - lower > 1 {
                    let mid = (lower + upper) / 2
                    if starts[mid] <= glyph.index { lower = mid } else { upper = mid }
                }
                guard lower < glyphs.count else { continue }
                if trackOrder, glyphs[lower].isEmpty { order.append(lower) }
                glyphs[lower].append((run.fontName, glyph, run.fontSlot))
            }
        }
        if trackOrder, reordered {
            if order.count < glyphs.count {
                // Keep zero-glyph ligature continuations adjacent to their base.
                // They still occupy slots in the SVG's positioning lists.
                var complete = Array(glyphs.indices.prefix { glyphs[$0].isEmpty })
                for index in order {
                    complete.append(index)
                    var next = index + 1
                    while next < glyphs.count, glyphs[next].isEmpty {
                        complete.append(next)
                        next += 1
                    }
                }
                order = complete
            }
        }
        let reorderedClusters = trackOrder && reordered && !order.elementsEqual(characters.indices)
        // a character's glyphs are placed about its leftmost one; a mark with no advance of its own (a
        // combining character in a tspan of its own) is placed from where the characters before it
        // end, so it keeps its place over its base
        let metrics = runs.first?.synthesizedVerticalMetrics
        var end = LayerTree.Float(0)
        func cluster(_ glyphs: [(String, ShapedGlyph, Int?)]) -> ShapedCharacter {
            let advance = glyphs.reduce(0) { $0 + $1.1.advance }
            let start = advance == 0 ? end : glyphs.map(\.1.x).min() ?? end
            let displacement = visualOrder && reordered && !reorderedClusters ? start - end : 0
            end += advance
            // Synthesize one cell per grapheme. Keep dependent marks and variation
            // selectors with their base instead of giving them extra line advances.
            let cell = advance > 0 ? metrics : nil
            let correction = (cell?.ascent ?? 0) - (glyphs.first?.1.uprightOrigin?.x ?? 0)
            return ShapedCharacter(
                advance: cell?.advance ?? advance,
                glyphs: glyphs.map {
                    var origin = $0.1.uprightOrigin
                    if cell != nil { origin?.x += correction }
                    return CharacterGlyph(
                        fontName: $0.0,
                        fontSlot: $0.2,
                        glyph: $0.1.glyph,
                        offset: LayerTree.Point($0.1.x - start, -$0.1.y),
                        uprightOrigin: origin
                    )
                },
                usesColorFont: glyphs.contains { $0.1.usesColorFont },
                visualOffset: displacement
            )
        }
        guard reorderedClusters else { return glyphs.map(cluster) }

        // A mark in a separate span has no advance. Its offset is relative to
        // the preceding visual cells, even when its base occurs later in paint
        // order. Return the cells in logical order for the positioning lists.
        reportOrder?(order)
        var result = Array(repeating: ShapedCharacter(advance: 0, glyphs: []), count: characters.count)
        for index in order { result[index] = cluster(glyphs[index]) }
        return result
    }

    /// CSS Text 3 §8.2: `letter-spacing` is not applied to cursive scripts, whose letters join
    static func isCursive(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0600...0x06FF, 0x0700...0x074F, 0x0750...0x077F, 0x07C0...0x07FF,
                0x0860...0x086F, 0x08A0...0x08FF, 0x1800...0x18AF,
                0xFB50...0xFDFF, 0xFE70...0xFEFF:
                return true
            default:
                return false
            }
        }
    }

    /// CSS Text 3 §8.1: the word-separator characters `word-spacing` is added after
    static func isWordSeparator(_ character: Character) -> Bool {
        switch character {
        case " ", "\u{00A0}", "\u{1361}", "\u{10100}", "\u{10101}", "\u{1039F}", "\u{1091F}":
            return true
        default:
            return false
        }
    }

    #if canImport(CoreText)
    /// Local Helvetica, Times and Courier need additional headroom in web documents.
    /// Embedded fonts already carry the metrics selected by the author.
    static func browserAscent(of face: CTFont, attributes: LayerTree.TextAttributes) -> LayerTree.Float {
        browserAscent(of: face, primary: attributes.font.first)
    }

    static func normalLineHeight(ascent: LayerTree.Float, face: CTFont) -> LayerTree.Float {
        ascent.rounded() + LayerTree.Float(CTFontGetDescent(face)).rounded()
            + LayerTree.Float(CTFontGetLeading(face)).rounded()
    }

    static func browserAscent(of face: CTFont, primary: LayerTree.TextAttributes.Font?) -> LayerTree.Float {
        let ascent = LayerTree.Float(CTFontGetAscent(face))
        switch primary {
        case .restricted(let font, _): return browserAscent(of: face, primary: font)
        case .truetype, .synthesized: return ascent
        default:
            let family = CTFontCopyFamilyName(face) as String
            guard family == "Helvetica" || family == "Times" || family == "Courier" else { return ascent }
            return ascent + (0.15 * (ascent + LayerTree.Float(CTFontGetDescent(face)))).rounded()
        }
    }

    /// Shapes `text` in the font of `attributes`: its glyphs in line order, in runs of one face each.
    /// The only place text is shaped; `makeAdvance` and `makeYOffset` are the only other places that
    /// ask CoreText for widths and metrics.
    /// - Parameter ligatures: false keeps only the ligatures the script requires
    static func makeShapedText(
        _ text: String,
        with attributes: LayerTree.TextAttributes,
        ligatures: Bool = true,
        kerning: Bool = true,
        verticalForms: Bool = false,
        sourceIndices: [Int] = []
    ) -> [ShapedRun] {
        let font = CGProvider.createFont(for: attributes)
        let line = text.toLine(
            font: font.font,
            kerning: kerning,
            ligatures: ligatures,
            rightToLeft: !verticalForms && attributes.direction == .rtl,
            bidi: verticalForms ? .normal : attributes.unicodeBidi,
            verticalForms: verticalForms,
            language: attributes.language,
            subsets: font.subsets
        )
        let metrics = verticalForms ? synthesizedVerticalMetrics(font: font.font, attributes: attributes) : nil
        return shapedRuns(line, verticalForms: verticalForms, metrics: metrics, sourceIndices: sourceIndices) { _ in
            font
        }
    }

    /// Read the native runs from a single-font line or an attributed paragraph.
    /// The optional index map excludes synthetic Unicode direction controls.
    static func shapedRuns(
        _ line: CTLine,
        verticalForms: Bool = false,
        metrics: VerticalMetrics? = nil,
        sourceIndices: [Int] = [],
        fontForRun: (NSDictionary) -> CGProvider.SyntheticFont
    ) -> [ShapedRun] {
        let glyphRuns = CTLineGetGlyphRuns(line)
        var runs = [ShapedRun]()
        // synthesized bold widens each glyph's advance, moving the glyphs after it
        var boldAdvance = CGFloat(0)
        var verticalPen = CGFloat(0)
        for runIndex in 0..<CFArrayGetCount(glyphRuns) {
            let run = unsafeBitCast(CFArrayGetValueAtIndex(glyphRuns, runIndex), to: CTRun.self)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let font = fontForRun(attributes)
            let face = "".resolveRunFont(attributes: attributes, fallback: font.font)
            let slot = font.subsets?.index(in: attributes, for: face)
            let boldOffset =
                font.synthesis(for: face, index: slot).contains(.bold) ? String.syntheticBoldOffset(for: face) : 0
            let usesColorFont = CTFontGetSymbolicTraits(face).contains(.traitColorGlyphs)
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var ids = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            let all = CFRange(location: 0, length: 0)
            CTRunGetGlyphs(run, all, &ids)
            CTRunGetPositions(run, all, &positions)
            CTRunGetAdvances(run, all, &advances)
            CTRunGetStringIndices(run, all, &indices)
            var glyphs = [ShapedGlyph]()
            for i in 0..<count {
                var index = indices[i]
                if !sourceIndices.isEmpty {
                    guard sourceIndices.indices.contains(index), sourceIndices[index] >= 0 else { continue }
                    index = sourceIndices[index]
                }
                let position = positions[i]
                let origin: LayerTree.Point? =
                    verticalForms
                    ? .init(LayerTree.Float(-position.y - verticalPen), LayerTree.Float(-position.x))
                    : nil
                glyphs.append(
                    ShapedGlyph(
                        glyph: UInt16(ids[i]),
                        x: LayerTree.Float((verticalForms ? verticalPen : position.x) + boldAdvance),
                        y: verticalForms ? 0 : LayerTree.Float(position.y),
                        advance: LayerTree.Float(advances[i].width + boldOffset),
                        index: index,
                        usesColorFont: usesColorFont,
                        uprightOrigin: origin
                    )
                )
                boldAdvance += boldOffset
                if verticalForms { verticalPen += advances[i].width }
            }
            runs.append(
                ShapedRun(
                    fontName: CTFontCopyPostScriptName(face) as String,
                    fontSlot: slot,
                    glyphs: glyphs,
                    synthesizedVerticalMetrics: metrics,
                    rightToLeft: CTRunGetStatus(run).contains(.rightToLeft)
                )
            )
        }
        return runs
    }
    #else
    static func makeShapedText(
        _ text: String,
        with attributes: LayerTree.TextAttributes,
        ligatures: Bool = true,
        kerning: Bool = true,
        verticalForms: Bool = false,
        sourceIndices: [Int] = []
    ) -> [ShapedRun] {
        []
    }
    #endif
}
