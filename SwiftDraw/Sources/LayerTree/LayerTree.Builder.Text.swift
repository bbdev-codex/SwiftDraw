//
//  LayerTree.Builder.Text.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 26/8/22.
//  Copyright 2022 Simon Whitty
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
//

// Convert a DOM.SVG into a layer tree

import SwiftDrawDOM
import Foundation
#if canImport(CoreText)
import CoreText
#endif

extension LayerTree.Builder {

    /// SwiftDraw fork change. A text node owns one immutable snapshot. Long labels
    /// should not allocate the entire paint, stroke and font state for each character.
    final class TextRunStyle {
        let state: State
        let scope: TextBidiScope?
        let baselineAdjustment: LayerTree.Float

        init(_ state: State, scope: TextBidiScope? = nil) {
            self.state = state
            self.scope = scope
            self.baselineAdjustment = LayerTree.Builder.lengthOffset(state.baselineShifts)
        }
    }

    // SwiftDraw fork change. The cell of a cluster has the full shaped advance.
    // Marks and other glyph offsets within it do not change its dimensions.
    struct TextPathCell {
        let origin: LayerTree.Point
        let advance: LayerTree.Float
    }

    /// A run of characters placed on the line, with the state of its innermost `<tspan>`
    struct TextRunPlacement {
        var string: String
        let style: TextRunStyle
        var state: State { style.state }
        /// The start of the run on the baseline, before `text-anchor` and the baseline shift
        var origin: LayerTree.Point
        /// from the origin to the end of its last character, without the spacing after it
        var advance: LayerTree.Float = 0
        /// the leftmost start and rightmost end of its characters' cells on the line: with `dx` within
        /// the run, a character can start before the run's origin
        var extent: ClosedRange<LayerTree.Float>?
        /// Cross-axis positions of the glyph cells, excluding accents and
        /// other offsets the font applies within each cell.
        var baselines: ClosedRange<LayerTree.Float>?
        /// `rotate` of a single character in degrees, about its origin
        var rotate: LayerTree.Float = 0
        /// Its glyphs, each placed on the line (before `text-anchor` and the baseline shift), when its
        /// characters are not laid out as the font would on its own: spacing or `dx` / `dy` within
        /// it, or a rotated character. nil draws `string` as text.
        var glyphs: [PlacedGlyph]?
        var pathCells: [TextPathCell] = []
        var usesColorFont = false

        var horizontalExtent: ClosedRange<LayerTree.Float> {
            if let extent { return extent }
            let end = origin.x + advance
            return min(origin.x, end)...max(origin.x, end)
        }
    }

    struct PlacedGlyph: Equatable {
        var fontName: String
        var fontSlot: Int?
        var glyph: UInt16
        var position: LayerTree.Point
        /// `lengthAdjust="spacingAndGlyphs"`: the glyph is stretched horizontally about its origin
        var scaleX: LayerTree.Float = 1
        /// On a path every glyph of a cluster turns about the same typographic midpoint.
        var pathMidpoint: LayerTree.Float?
        /// Translation in inline / cross coordinates after undoing the vertical line's rotation.
        var uprightOrigin: LayerTree.Point?
    }

    /// SVG 2 §11.5.3 text chunk: runs drawn one after the other from an absolute position.
    /// `text-anchor` shifts the chunk as a whole.
    struct TextChunk {
        var runs = [TextRunPlacement]()
        // Reordering can put a different span first on the screen. Keep the
        // anchor of the first logical character of the chunk.
        var logicalAnchor: DOM.TextAnchor?
        /// Relative vertical shifts continue across consecutive text paths.
        var finalY: LayerTree.Float = 0

        var anchor: DOM.TextAnchor {
            logicalAnchor ?? runs.first?.state.physicalAnchor ?? .start
        }

        /// SVG 2 §11.5.2 "Apply anchoring": the chunk spans from the leftmost to the rightmost edge
        /// of its runs (a negative `dx` can move a run before the first), and that span is aligned
        /// to the chunk's first position.
        var shift: LayerTree.Float {
            guard let x = runs.first?.origin.x else { return 0 }
            var minX = LayerTree.Float.infinity
            var maxX = -LayerTree.Float.infinity
            for run in runs {
                let extent = run.horizontalExtent
                minX = min(minX, extent.lowerBound)
                maxX = max(maxX, extent.upperBound)
            }
            switch anchor {
            case .start: return x - minX
            case .middle: return x - (minX / 2 + maxX / 2)
            case .end: return x - maxX
            }
        }
    }

    /// A typographic character (a grapheme cluster) of the text, with the state of its innermost
    /// `<tspan>` and its resolved position adjustments (SVG 2 §11.5.2)
    struct TextCharacter {
        var character: Character
        let style: TextRunStyle
        var controls: TextDirectionControls?
        var state: State { style.state }
        var x: LayerTree.Float?
        var y: LayerTree.Float?
        var dx: LayerTree.Float = 0
        var dy: LayerTree.Float = 0
        var rotate: LayerTree.Float = 0
        var singleDX = false
        var singleDY = false
    }

    /// Literal bidi controls affect shaping, but occupy no SVG positioning
    /// slots. Only a character beside such a control needs this storage.
    final class TextDirectionControls {
        var before = ""
        var after = ""
    }

    /// The typographic characters of `text`, in order, each with the `x`, `y`, `dx`, `dy` and `rotate`
    /// that apply to it. A list indexes the characters of its element, descendants included; a
    /// descendant's own list overrides it for the characters it covers. Characters past the end of a
    /// list take no value, except for `rotate`, whose last value repeats. A `<tspan>` with
    /// `display="none"` has no addressable characters.
    func makeTextCharacters(for text: DOM.Text, with state: State) -> [TextCharacter] {
        collectTextCharacters(for: text, with: state).characters
    }

    /// The `textLength` of `<text>` or a `<tspan>`: the advance its characters are fitted to
    struct TextLength: Equatable {
        /// its characters, as indices of `makeTextCharacters`
        var range: Range<Int>
        var length: LayerTree.Float
        var adjust: DOM.LengthAdjust
    }

    /// Every `textLength` of the text, innermost first (SVG 2 §11.5.2 "Resolve text length")
    func makeTextLengths(for text: DOM.Text, with state: State) -> [TextLength] {
        collectTextCharacters(for: text, with: state).lengths
    }

    /// Only hidden labels need this check. Resolve the cascade without allocating character
    /// arrays or shaping hidden text. Leave diagnostics to the normal layout pass.
    func hasVisibleText(in text: DOM.Text, isClip: Bool = false) -> Bool {
        func visibility(of element: DOM.GraphicsElement, inheriting parent: DOM.Visibility) -> DOM.Visibility? {
            let attributes = DOM.presentationAttributes(for: element, styles: svg.styles)
            guard attributes.display != DOM.DisplayMode.none, isClip || attributes.opacity != 0 else { return nil }
            return attributes.visibility ?? parent
        }

        func contains(_ runs: [DOM.TextRun], _ inherited: DOM.Visibility) -> Bool {
            guard SVGResourceBudget.spend(runs.count) else { return false }
            for run in runs {
                switch run {
                case .text(let value):
                    if inherited == .visible, !value.isEmpty { return true }
                case .spaceBeforePath:
                    continue
                case .span(let span):
                    guard let child = visibility(of: span, inheriting: inherited) else { continue }
                    if child == .visible, span.unresolvedReference { return true }
                    if contains(span.runs, child) { return true }
                }
            }
            return false
        }

        func selected(_ section: DOM.Text.Section) -> Bool {
            guard SVGResourceBudget.spend() else { return false }
            switch section {
            case .inline(let runs): return contains(runs, .hidden)
            case .path(let path):
                guard let child = visibility(of: path, inheriting: .hidden) else { return false }
                return contains(path.runs, child)
            }
        }
        if text.sections.isEmpty && text.omittedSections.isEmpty { return contains(text.runs, .hidden) }
        return text.sections.contains(where: selected) || text.omittedSections.contains(where: selected)
    }

    /// Inline elements have no compositing layer of their own. A child can restore visibility,
    /// but cannot undo a transparent ancestor. Keep the hidden characters for positioning.
    func textChildState(for element: DOM.GraphicsElement, inheriting parent: State, isClip: Bool) -> State {
        var state = createState(for: element, inheriting: parent)
        state.fontUsage = parent.fontUsage
        if isClip {
            // A clip uses the text's shape even if the corresponding paint has zero opacity.
            state.fullyTransparent = false
        } else if state.opacity == 0 || parent.opacity == 0 {
            state.opacity = 0
            state.visibility = .hidden
        } else {
            state.spanOpacity = parent.spanOpacity * state.opacity
        }
        return state
    }

    struct TextInput {
        var characters: [TextCharacter]
        var lengths: [TextLength]

        var hasVisibleText: Bool {
            characters.contains { $0.state.visibility == .visible }
        }
    }

    // SwiftDraw fork change. SVG 2 §11.5.1 indexes lists by Unicode code point.
    // Only labels with a multi-scalar cluster need a map from the shaper's
    // grapheme ranges to those positions. Include a sentinel for the last range.
    private struct TextPositionIndex {
        private var starts = [Int]()
        private(set) var count = 0

        mutating func append(_ character: Character) {
            let width = character.isASCII ? 1 : character.unicodeScalars.count
            if width > 1, starts.isEmpty { starts = Array(0...count) }
            count += width
            if !starts.isEmpty { starts.append(count) }
        }

        subscript(index: Int) -> Int {
            starts.isEmpty ? index : starts[index]
        }
    }

    /// One cursor per layout. Keep the original list lengths for bidi layout
    /// even when a path or straight section has only one value left to apply.
    final class TextPositionCursor {
        let text: DOM.Text
        var offset = 0
        var pending = LayerTree.Point.zero

        init(_ text: DOM.Text) {
            self.text = text
        }
    }

    /// A path containing only discarded text cannot turn a final space into an interior space.
    /// Test the same character and display rules as collection without shaping or resolving geometry.
    private func hasTextPosition(on path: DOM.TextPath) -> Bool {
        func displayed(_ element: DOM.GraphicsElement) -> Bool {
            DOM.presentationAttributes(for: element, styles: svg.styles).display != DOM.DisplayMode.none
        }
        func containsPosition(_ runs: [DOM.TextRun]) -> Bool {
            guard SVGResourceBudget.spend(runs.count) else { return false }
            for run in runs {
                switch run {
                case .text(let value):
                    guard SVGResourceBudget.spend(value.utf8.count) else { return false }
                    if value.contains(where: DOM.TextRun.occupiesTextPosition) { return true }
                case .span(let span):
                    if !span.unresolvedReference, displayed(span), containsPosition(span.runs) { return true }
                case .spaceBeforePath:
                    continue
                }
            }
            return false
        }
        return displayed(path) && containsPosition(path.runs)
    }

    func collectTextCharacters(
        for text: DOM.Text,
        with state: State,
        reportMissingReferences: Bool = false,
        isClip: Bool = false,
        cursor: TextPositionCursor? = nil,
        continuation: LayerTree.Point? = nil
    ) -> TextInput {
        // Charge before any character or per-run arrays are allocated.
        guard SVGResourceBudget.spend(64 * text.value.utf8.count) else {
            return TextInput(characters: [], lengths: [])
        }
        struct Lists {
            var range: Range<Int>
            var offset = 0
            var x: [DOM.Coordinate]
            var y: [DOM.Coordinate]
            var dx: [DOM.Coordinate]
            var dy: [DOM.Coordinate]
            var rotate: [DOM.Float]
        }
        // when an element's characters are complete: descendants first
        var lengths = [TextLength]()
        var characters = [TextCharacter]()
        var positions = TextPositionIndex()
        var pendingControls = ""
        // in document order, so an ancestor's lists are applied before its descendants'
        var lists = [Lists]()

        func collect(_ runs: [DOM.TextRun], state: State, scope: TextBidiScope? = nil) {
            for run in runs {
                switch run {
                case .text(let string):
                    let style = TextRunStyle(state.applyingSpanOpacity(), scope: scope)
                    let start = characters.count
                    for character in string {
                        // SVG 2 §11.5.2. Single-line layout never breaks at
                        // a soft hyphen. Preserve direction marks for Core Text.
                        guard DOM.TextRun.occupiesTextPosition(character) else {
                            if character != "\u{00AD}" { pendingControls.append(character) }
                            continue
                        }
                        var item = TextCharacter(character: character, style: style)
                        if !pendingControls.isEmpty {
                            let controls = TextDirectionControls()
                            controls.before = pendingControls
                            item.controls = controls
                            pendingControls = ""
                        }
                        positions.append(character)
                        characters.append(item)
                    }
                    if characters.count > start { finishControls() }
                case .spaceBeforePath(let path):
                    // The conditional space does not appear in text.value. Charge and lay it out
                    // here so positioning lists, anchors, span fitting and measurement all agree.
                    guard let last = characters.last, last.character != " ",
                        SVGResourceBudget.spend(64), hasTextPosition(on: path)
                    else { continue }
                    collect([.text(" ")], state: state, scope: scope)
                case .span(let span):
                    var spanState = textChildState(for: span, inheriting: state, isClip: isClip)
                    // Inline spans share the line's writing mode, but can change glyph orientation.
                    spanState.writingMode = state.writingMode
                    guard spanState.display != .none else { continue }
                    if span.unresolvedReference {
                        // A missing tref has no characters to charge. Measurements may
                        // visit it too, but only selected paint content reports an omission.
                        guard SVGResourceBudget.spend() else { return }
                        if reportMissingReferences, spanState.visibility == .visible {
                            spanState.reportMissingLabel("Unresolved or external SVG text reference")
                        }
                        continue
                    }
                    let index = lists.count
                    let start = characters.count
                    lists.append(
                        Lists(
                            range: start..<start,
                            x: span.xList,
                            y: span.yList,
                            dx: span.dxList,
                            dy: span.dyList,
                            rotate: span.rotateList
                        )
                    )
                    var context = scope
                    // A nested paint change stays in its enclosing context. An
                    // explicitly declared embedding starts a distinct scope,
                    // even when it uses the same mode as its parent.
                    if spanState.unicodeBidi != .normal,
                        spanState.unicodeBidi != state.unicodeBidi
                            || DOM.presentationAttributes(for: span, styles: svg.styles).unicodeBidi
                                == spanState.unicodeBidi,
                        let controls = spanState.unicodeBidi.controls(rtl: spanState.direction == .rtl)
                    {
                        context = TextBidiScope(parent: scope, controls: controls)
                    }
                    collect(span.runs, state: spanState, scope: context)
                    lists[index].range = start..<characters.count
                    if let length = span.textLength {
                        lengths.append(
                            TextLength(
                                range: start..<characters.count,
                                length: LayerTree.Float(length),
                                adjust: span.lengthAdjust ?? .spacing
                            )
                        )
                    }
                }
            }
        }

        func finishControls() {
            guard !pendingControls.isEmpty, let last = characters.indices.last else { return }
            let controls = characters[last].controls ?? TextDirectionControls()
            controls.after.append(pendingControls)
            characters[last].controls = controls
            pendingControls = ""
        }
        var section = state
        // The work charged above includes the scan of this exact text.
        if fonts.hasSubsets { section.fontUsage = FontUsage(text.value) }
        collect(text.runs, state: section)
        finishControls()
        if let length = text.textLength {
            lengths.append(
                TextLength(
                    range: 0..<characters.count,
                    length: LayerTree.Float(length),
                    adjust: text.lengthAdjust ?? .spacing
                )
            )
        }
        guard !characters.isEmpty else { return TextInput(characters: [], lengths: lengths) }
        // A path's endpoint supplies only coordinates left unspecified by the
        // enclosing text and its descendants. Each axis can be overridden.
        characters[0].x = continuation?.x
        characters[0].y = continuation?.y
        let source = cursor?.text ?? text
        lists.insert(
            Lists(
                range: 0..<characters.count,
                offset: cursor?.offset ?? 0,
                x: source.xList,
                y: source.yList,
                dx: source.dxList,
                dy: source.dyList,
                rotate: source.rotateList
            ),
            at: 0
        )
        // Only a relative shift inside a cluster needs extra storage. Resolve
        // those shifts per code point before adding them to the next cluster,
        // since a child can override just one entry of its parent's list.
        var skipped = [LayerTree.Point]()
        for list in lists where !list.range.isEmpty {
            let first = positions[list.range.lowerBound]
            let end = positions[list.range.upperBound]
            let relative = max(list.dx.count, list.dy.count)
            let explicit = max(list.x.count, list.y.count, relative)
            let limit = list.rotate.isEmpty ? min(list.range.count, max(0, explicit - list.offset)) : list.range.count
            guard limit > 0 else { continue }
            // Short lists stop early. Repeated rotations and overlapping lists
            // at many nesting levels each pay for their covered range.
            guard SVGResourceBudget.spend(limit + min(end - first, max(0, relative - list.offset))) else {
                return TextInput(characters: [], lengths: [])
            }
            for index in list.range.prefix(limit) {
                let start = positions[index]
                let offset = list.offset + start - first
                if offset < list.x.count { characters[index].x = list.x[offset] }
                if offset < list.y.count { characters[index].y = list.y[offset] }
                if offset < list.dx.count {
                    characters[index].dx = list.dx[offset]
                    characters[index].singleDX = list.dx.count == 1
                }
                if offset < list.dy.count {
                    characters[index].dy = list.dy[offset]
                    characters[index].singleDY = list.dy.count == 1
                }
                if let last = list.rotate.last {
                    characters[index].rotate = offset < list.rotate.count ? list.rotate[offset] : last
                } else if offset >= explicit {
                    break
                }
                let stop = min(positions[index + 1], first + relative - list.offset)
                guard start + 1 < stop else { continue }
                if skipped.isEmpty { skipped = Array(repeating: .zero, count: positions.count) }
                for slot in (start + 1)..<stop {
                    let entry = list.offset + slot - first
                    if entry < list.dx.count { skipped[slot].x = list.dx[entry] }
                    if entry < list.dy.count { skipped[slot].y = list.dy[entry] }
                }
            }
        }
        var pending = cursor?.pending ?? .zero
        characters[0].dx += pending.x
        characters[0].dy += pending.y
        pending = .zero
        if !skipped.isEmpty {
            for index in characters.indices {
                for slot in (positions[index] + 1)..<positions[index + 1] {
                    pending.x += skipped[slot].x
                    pending.y += skipped[slot].y
                }
                if index + 1 < characters.count {
                    characters[index + 1].dx += pending.x
                    characters[index + 1].dy += pending.y
                    pending = .zero
                }
            }
        }
        cursor?.offset += positions.count
        cursor?.pending = pending
        return TextInput(characters: characters, lengths: lengths)
    }

    /// The characters of `text` laid out on one line, split into text chunks. Each character starts
    /// where the previous one's advance (and `letter-spacing` / `word-spacing`) ends, moved by its `dx`
    /// and `dy`; an absolute `x` or `y` starts a new chunk there.
    ///
    /// Characters are shaped together while they share a font, across text nodes and `dx` / `dy`,
    /// so kerning applies between them; each chunk is shaped on its own. A text node's characters
    /// that flow as the font lays them out are kept together as one run of text. Those with spacing
    /// or `dx` / `dy` between them, or rotated, are placed glyph by glyph from the shaping.
    func makeTextChunks(
        for text: DOM.Text,
        with state: State,
        onPath: Bool = false,
        initialY: LayerTree.Float = 0
    ) -> [TextChunk] {
        makeTextChunks(collectTextCharacters(for: text, with: state), with: state, onPath: onPath, initialY: initialY)
    }

    func makeTextChunks(
        _ input: consuming TextInput,
        with state: State,
        onPath: Bool = false,
        initialY: LayerTree.Float = 0,
        splitBaselines: Bool = false,
        pathCellsOnly: Bool = false
    ) -> [TextChunk] {
        var characters = input.characters
        let lengths = input.lengths
        // SwiftDraw fork change. Finite inputs can overflow after resolving em lengths
        // or fitting a textLength. A NaN cannot be used to construct a ClosedRange.
        func invalidLayout() -> [TextChunk] {
            state.reportMissingLabel("SVG text layout exceeded the coordinate range")
            return []
        }
        guard initialY.isFinite,
            characters.allSatisfy({
                $0.state.textOverflow.isEmpty && $0.state.fontSize.isFinite
                    && $0.state.letterSpacing.isFinite && $0.state.wordSpacing.isFinite
            })
        else { return invalidLayout() }
        let vertical = state.writingMode != .horizontal
        if vertical {
            // Lay out a vertical line in normalized coordinates (inline, cross) = (y, -x).
            // This keeps anchor, lists, textLength and path offsets on the same inline axis.
            for index in characters.indices {
                let original = characters[index]
                characters[index].x = original.y
                characters[index].y = onPath ? nil : original.x.map { -$0 }
                characters[index].dx = original.dy
                characters[index].dy = -original.dx
                characters[index].singleDX = original.singleDY
                characters[index].singleDY = original.singleDX
            }
        } else if onPath {
            // SVG 2 §11.8.3. Absolute x positions become path offsets. For horizontal text,
            // only relative dy moves a glyph off its baseline, and absolute y is ignored.
            for index in characters.indices { characters[index].y = nil }
        }
        // a font-size of 0 draws nothing (CoreText would fall back to its default size): such
        // characters keep their index, for the lists and text lengths, but are not laid out
        let isDrawn = characters.map { $0.state.fontSize > 0 }
        var shaped: [ShapedCharacter]
        var reordered = [(start: Int, order: [Int])]()
        let drawnIndices = isDrawn.contains(false) ? characters.indices.filter { isDrawn[$0] } : nil
        let shapes = makeShapedCharacters(
            for: drawnIndices?.map { characters[$0] } ?? characters,
            onPath: onPath,
            paragraph: (state.direction, state.unicodeBidi)
        ) { start, order in
            reordered.append((start, order))
        }
        if let drawnIndices {
            guard shapes.count == drawnIndices.count else { return [] }
            shaped = Array(repeating: ShapedCharacter(advance: 0, glyphs: []), count: characters.count)
            for (index, shape) in zip(drawnIndices, shapes) {
                shaped[index] = shape
            }
        } else {
            shaped = shapes
            guard shaped.count == characters.count else { return [] }
        }

        var chunks = [TextChunk]()
        var current = TextChunk()
        var pen = LayerTree.Point(0, initialY)

        struct Segment {
            var string: String
            let style: TextRunStyle
            var rotate: LayerTree.Float
            /// `lengthAdjust="spacingAndGlyphs"`: the horizontal scale of its glyphs
            var scale: LayerTree.Float
            var origin: LayerTree.Point
            var glyphs = [PlacedGlyph]()
            var pathCells = [TextPathCell]()
            /// laid out as the font would on its own: drawn as text
            var isNatural = true
            var usesColorFont = false
            /// where its last character ends, before the spacing after it
            var end: LayerTree.Float
            /// the spacing after its last character
            var spacing: LayerTree.Float = 0
            /// the leftmost start and rightmost end of its characters
            var extent: ClosedRange<LayerTree.Float>
            var baselines: ClosedRange<LayerTree.Float>
        }
        var segment: Segment?

        func flush() {
            guard let s = segment else { return }
            current.runs.append(
                TextRunPlacement(
                    string: s.string,
                    style: s.style,
                    origin: s.origin,
                    advance: s.end - s.origin.x,
                    extent: s.extent,
                    baselines: s.baselines,
                    rotate: s.rotate,
                    glyphs: s.isNatural && !onPath && !vertical ? nil : s.glyphs,
                    pathCells: s.pathCells,
                    usesColorFont: s.usesColorFont
                )
            )
            segment = nil
        }

        // CSS Text 3 §8.2: no letter-spacing within cursive scripts, whose letters join. Spaces and
        // punctuation beside a cursive letter belong to its run, so they take none either.
        let isCursive = characters.indices.map { index -> Bool in
            let character = characters[index].character
            if Self.isCursive(character) { return true }
            guard !character.isLetter && !character.isNumber else { return false }
            let previous = index > 0 && Self.isCursive(characters[index - 1].character)
            let next = index + 1 < characters.count && Self.isCursive(characters[index + 1].character)
            return previous || next
        }
        // CSS Text 3 §8: the spacing after each typographic character
        var spacings = characters.indices.map { index -> LayerTree.Float in
            let character = characters[index]
            var spacing = isCursive[index] ? 0 : character.state.letterSpacing
            if Self.isWordSeparator(character.character) {
                spacing += character.state.wordSpacing
            }
            return spacing
        }
        let visualOrder = TextVisualOrder(
            groups: reordered,
            characters: &characters,
            drawnIndices: drawnIndices,
            spacings: spacings,
            projectedOrFitted: onPath || vertical || !lengths.isEmpty
        )
        let advances = shaped.map(\.advance)
        let fitted = Self.makeFittedSpacing(
            lengths,
            characters: characters,
            isDrawn: isDrawn,
            advances: advances,
            spacings: spacings,
            visualOrder: visualOrder
        )
        spacings = fitted.spacings
        let scales = fitted.scales

        for position in characters.indices {
            guard isDrawn[position] else { continue }
            let logical = visualOrder[position]
            let index = logical ?? position
            let character = characters[index]
            let shape = shaped[index]
            let slot = characters[position]
            let scale = scales[index]
            let isAbsolute = slot.x != nil || slot.y != nil
            let isMoved = character.dx != 0 || character.dy != 0
            if isAbsolute {
                flush()
                if !current.runs.isEmpty {
                    chunks.append(current)
                    current = TextChunk()
                }
                pen = LayerTree.Point(slot.x ?? pen.x, slot.y ?? pen.y)
            }
            if current.logicalAnchor == nil { current.logicalAnchor = slot.state.physicalAnchor }
            pen.x += character.dx
            pen.y += character.dy
            let advance = shape.advance * scale
            let visualX = pen.x + shape.visualOffset * scale
            let spacing = spacings[index]
            guard pen.x.isFinite, (pen.y + character.style.baselineAdjustment).isFinite,
                (character.rotate * .pi).isFinite,
                scale.isFinite, advance.isFinite, visualX.isFinite,
                (pen.x + advance).isFinite, (pen.x + advance + spacing).isFinite
            else { return invalidLayout() }

            // SwiftDraw fork change. After shaping, keep cells on different
            // baselines separate for projected measurements of a text element.
            if var s = segment, s.style === character.style, s.rotate == 0, character.rotate == 0,
                s.scale == scale, !isAbsolute,
                character.dy == 0 || (!splitBaselines && character.state.decorationPaints.isEmpty)
            {
                // spacing or a move between two characters: they are no longer where the font puts them
                if s.spacing != 0 || isMoved || logical != nil || character.controls != nil { s.isNatural = false }
                if character.dy != 0 {
                    s.baselines = min(s.baselines.lowerBound, pen.y)...max(s.baselines.upperBound, pen.y)
                }
                segment = s
            } else {
                flush()
                segment = Segment(
                    string: "",
                    style: character.style,
                    rotate: character.rotate,
                    scale: scale,
                    origin: pen,
                    isNatural: character.rotate == 0 && scale == 1 && logical == nil && character.controls == nil,
                    end: pen.x,
                    extent: pen.x...pen.x,
                    baselines: pen.y...pen.y
                )
            }

            // SwiftDraw fork change. Keep the cluster advance alongside the glyphs so a path
            // used for a fill or a filter can reuse its own layout. Measuring alone needs no ink.
            if onPath, !shape.glyphs.isEmpty, scale > 0 {
                segment?.pathCells.append(TextPathCell(origin: LayerTree.Point(visualX, pen.y), advance: advance))
            }
            if !pathCellsOnly {
                if shape.usesColorFont { segment?.usesColorFont = true }
                segment?.string.append(character.character)
                segment?.glyphs.append(
                    contentsOf: shape.glyphs.map {
                        PlacedGlyph(
                            fontName: $0.fontName,
                            fontSlot: $0.fontSlot,
                            glyph: $0.glyph,
                            position: LayerTree.Point(visualX + $0.offset.x * scale, pen.y + $0.offset.y),
                            scaleX: scale,
                            pathMidpoint: onPath || vertical ? visualX + shape.advance * scale / 2 : nil,
                            uprightOrigin: $0.uprightOrigin
                        )
                    }
                )
            }
            let cell = min(pen.x, pen.x + advance)...max(pen.x, pen.x + advance)
            pen.x += advance
            segment?.end = pen.x
            if let extent = segment?.extent {
                segment?.extent = min(extent.lowerBound, cell.lowerBound)...max(extent.upperBound, cell.upperBound)
            }

            pen.x += spacing
            current.finalY = pen.y
            segment?.spacing = spacing
        }
        flush()
        if !current.runs.isEmpty {
            chunks.append(current)
        }
        for chunk in chunks {
            let shift = chunk.shift
            guard shift.isFinite else { return invalidLayout() }
            for run in chunk.runs {
                let extent = run.horizontalExtent
                guard run.advance.isFinite, (extent.upperBound - extent.lowerBound).isFinite,
                    (extent.lowerBound + shift).isFinite, (extent.upperBound + shift).isFinite
                else { return invalidLayout() }
                if let b = run.baselines, !(b.upperBound - b.lowerBound).isFinite { return invalidLayout() }
            }
        }
        return chunks
    }

    /// SVG 2 §11.5.2 "Resolve text length": fits the characters of each element with a `textLength`,
    /// innermost first, by changing the spacing after each of its characters (`spacing`), or by
    /// scaling their advances, the spacing between them and their glyphs (`spacingAndGlyphs`). The
    /// characters after the element move with it. An element spanning multiple chunks is skipped.
    static func makeFittedSpacing(
        _ lengths: [TextLength],
        characters: [TextCharacter],
        isDrawn: [Bool],
        advances: [LayerTree.Float],
        spacings: [LayerTree.Float],
        visualOrder: TextVisualOrder = TextVisualOrder()
    )
        -> (spacings: [LayerTree.Float], scales: [LayerTree.Float])
    {
        var fitted = spacings
        var scales = Array(repeating: LayerTree.Float(1), count: characters.count)
        guard !lengths.isEmpty else { return (fitted, scales) }

        // SwiftDraw fork change. A resolved descendant counts as one character
        // with a fixed advance. Only its outer gaps belong to the parent.
        struct Item {
            let first: Int
            let last: Int
            let fixed: LayerTree.Float?
        }

        // Reordering can put a sibling inside the visual span of a fitted child.
        // Treat overlapping intervals as a unit. Inserting a parent gap or
        // rescaling the intervening letter would move the child's far edge.
        func mergeOverlaps(in items: inout [Item], from start: Int, positions: [Int]) {
            var end = start
            for index in (start + 1)..<items.count {
                let current = items[end]
                let next = items[index]
                guard positions[current.last] > positions[next.first] else {
                    end += 1
                    items[end] = next
                    continue
                }
                let endsLater = positions[next.last] > positions[current.last]
                let interior = endsLater ? current.last : next.last
                let firstWidth = current.fixed ?? advances[current.first]
                let nextWidth = next.fixed ?? advances[next.first]
                fitted[interior] = spacings[interior]
                items[end] = Item(
                    first: current.first,
                    last: endsLater ? next.last : current.last,
                    fixed: firstWidth + nextWidth + spacings[interior] + characters[next.first].dx
                )
            }
            items.removeSubrange((end + 1)...)
        }

        func fit(_ items: ArraySlice<Item>, to length: TextLength) -> LayerTree.Float {
            // Measure from the original spacing and the next visual character's dx.
            // Any extra trailing gap from a child's fit ends outside its textLength.
            let gaps = zip(items, items.dropFirst()).map { spacings[$0.last] + characters[$1.first].dx }
            var fixed: LayerTree.Float = 0
            var flexible: LayerTree.Float = 0
            var hasChild = false
            for item in items {
                if let width = item.fixed {
                    hasChild = true
                    fixed += width
                } else {
                    flexible += advances[item.first]
                }
            }
            flexible += gaps.reduce(0, +)
            let available = length.length - fixed
            if length.adjust == .spacingAndGlyphs, flexible > 0, available > 0 || (available == 0 && !hasChild) {
                let scale = available / flexible
                for item in items {
                    if item.fixed == nil { scales[item.first] = scale }
                    fitted[item.last] = spacings[item.last]
                }
                for (item, gap) in zip(items, gaps) {
                    fitted[item.last] += gap * (scale - 1)
                }
            } else {
                // With no scalable advance or no room for the fixed spans, only
                // the gaps between items can change without reversing glyphs.
                guard items.count > 1, length.adjust == .spacing || hasChild
                else { return fixed + flexible }
                let delta = (available - flexible) / LayerTree.Float(items.count - 1)
                // Only spacing adds a trailing gap for following text (as resvg).
                for item in items { fitted[item.last] = spacings[item.last] + delta }
                if length.adjust == .spacingAndGlyphs, let end = items.last?.last { fitted[end] = spacings[end] }
            }
            return length.length
        }

        // Lengths arrive in postorder. Read each character once, replacing a
        // completed span with one item before measuring the enclosing span.
        let positions = visualOrder.positions
        var items = [Item]()
        var next = max(0, lengths.lazy.map { $0.range.lowerBound }.min() ?? 0)
        var chunkStart = 0
        for length in lengths {
            let range = length.range.clamped(to: characters.indices)
            while next < range.upperBound {
                if characters[next].x != nil || characters[next].y != nil {
                    chunkStart = next
                    items.removeAll(keepingCapacity: true)
                }
                if isDrawn[next] { items.append(Item(first: next, last: next, fixed: nil)) }
                next += 1
            }
            guard range.lowerBound >= chunkStart else { continue }
            var start = items.count
            while start > 0, items[start - 1].first >= range.lowerBound { start -= 1 }
            guard start < items.count else { continue }
            if let positions, items.count - start > 1 {
                items[start...].sort { positions[$0.first] < positions[$1.first] }
                mergeOverlaps(in: &items, from: start, positions: positions)
            }
            let width = fit(items[start...], to: length)
            let span = Item(first: items[start].first, last: items[items.count - 1].last, fixed: width)
            items.removeSubrange(start...)
            items.append(span)
        }
        return (fitted, scales)
    }

    /// The glyphs of each character, shaped together while consecutive characters share a font
    /// (across text nodes, with their kerning), each text chunk on its own.
    func makeShapedCharacters(
        for characters: [TextCharacter],
        onPath: Bool = false,
        paragraph: (direction: DOM.TextDirection, bidi: DOM.UnicodeBidi)? = nil,
        reportOrder: ((Int, [Int]) -> Void)? = nil
    ) -> [ShapedCharacter] {
        var result = [ShapedCharacter]()
        var group = [TextCharacter]()
        var groupFont: (LayerTree.TextAttributes, Bool)?
        var groupFlow = GlyphFlow.horizontal
        let vertical = characters.first.map { $0.style.state.writingMode != .horizontal } ?? false
        var singleStyle: TextRunStyle?
        var singles = [UInt32: ShapedCharacter]()

        func shape() -> Bool {
            guard let (font, ligatures) = groupFont else { return true }
            defer { group.removeAll(keepingCapacity: true) }
            // Alternating orientations and absolute positions can force a separate
            // line per character. Only reuse single scalars under the exact same
            // style in this operation. Character equality folds canonical variants.
            var key: UInt32?
            if characters.count > 1, group.count == 1, let item = group.first, item.controls == nil,
                item.character.unicodeScalars.count == 1, let scalar = item.character.unicodeScalars.first
            {
                if singleStyle !== item.style {
                    singleStyle = item.style
                    singles.removeAll(keepingCapacity: true)
                }
                if let hit = singles[scalar.value] {
                    result.append(hit)
                    return true
                }
                key = scalar.value
            }
            // Line setup and font resolution have a fixed cost beyond the
            // variable charge for UTF-8 bytes and generated outline segments.
            guard SVGResourceBudget.spend(256) else { return false }
            let groupCharacters = group.map(\.character)
            var input = TextShapingBuffer()
            if group.contains(where: { $0.controls != nil }) { input.append(group[...]) }
            let runs = Self.makeShapedText(
                input.text.isEmpty ? String(groupCharacters) : input.text,
                with: font,
                ligatures: ligatures && groupFlow != .uprightHorizontal,
                kerning: !onPath && !vertical,
                verticalForms: groupFlow == .vertical,
                sourceIndices: input.sourceIndices
            )
            // Upright horizontal scripts use logical LTR order even under an
            // inherited RTL direction. Their cursive characters are isolated.
            let start = result.count
            let visual = groupFlow == .horizontal && (onPath || vertical)
            var clusters = Self.makeShapedCharacters(
                runs,
                for: groupCharacters,
                visualOrder: visual,
                reportOrder: groupFlow == .horizontal ? reportOrder.map { report in { report(start, $0) } } : nil
            )
            #if canImport(CoreText)
            if groupFlow == .uprightHorizontal {
                Self.orientHorizontalClustersUpright(&clusters, with: font)
            }
            #endif
            if let key, singles.count < 64, let cluster = clusters.first, cluster.glyphs.count <= 4 {
                singles[key] = cluster
            }
            result.append(contentsOf: clusters)
            return true
        }

        #if canImport(CoreText)
        // Each source text node owns a distinct style object. If both ends
        // belong to the same one, the whole label uses a single style.
        let mixedStyles = !vertical && characters.first?.style !== characters.last?.style
        var shapedThrough = 0
        #endif
        for (index, character) in characters.enumerated() {
            if index.isMultiple(of: 1024), Task.isCancelled { return [] }
            #if canImport(CoreText)
            if index < shapedThrough { continue }
            if mixedStyles, let paragraph, let reportOrder, index == 0 || character.x != nil || character.y != nil {
                let end = characters[(index + 1)...].firstIndex { $0.x != nil || $0.y != nil } ?? characters.endIndex
                let chunk = characters[index..<end]
                if Self.needsBidiParagraph(chunk, direction: paragraph.direction, mode: paragraph.bidi) {
                    guard shape() else { return [] }
                    groupFont = nil
                    guard
                        let runs = makeBidiParagraph(
                            chunk,
                            direction: paragraph.direction,
                            mode: paragraph.bidi,
                            kerning: !onPath
                        )
                    else { return [] }
                    var order: [Int]?
                    result.append(
                        contentsOf: Self.makeShapedCharacters(runs, for: chunk.map(\.character)) { order = $0 }
                    )
                    // A directional context can change punctuation even when
                    // no cluster moved. Retain the glyphs shaped in context.
                    reportOrder(index, order ?? Array(0..<chunk.count))
                    shapedThrough = end
                    continue
                }
            }
            #endif
            let flow =
                vertical
                ? GlyphFlow(character.character, orientation: character.style.state.textOrientation) : .horizontal
            let isolated = flow == .uprightHorizontal && Self.isCursive(character.character)
            let continues = character.x == nil && character.y == nil && !isolated && groupFlow == flow
            if group.last?.style === character.style {
                if !continues {
                    guard shape() else { return [] }
                    groupFlow = flow
                }
                group.append(character)
                continue
            }
            var font = makeTextAttributes(with: character.state)
            font.color = .none
            font.anchor = .start
            font.baseline = .auto
            // CSS Text 3 §8.2: letter-spacing turns optional ligatures off
            let key = (font, character.state.letterSpacing == 0)
            if continues, let current = groupFont, current.0 == key.0, current.1 == key.1 {
                group.append(character)
            } else {
                guard shape() else { return [] }
                groupFont = key
                groupFlow = flow
                group.append(character)
            }
        }
        guard shape() else { return [] }
        return result
    }

    /// Every run of the text, each drawn with its own state. A single run is returned as is, several
    /// within a layer; nil when nothing is drawn.
    /// - Parameter isClip: the text is part of a `<clipPath>`: its glyphs are filled white, whatever their paint
    func makeTextContents(
        from text: DOM.Text,
        with state: State,
        isClip: Bool = false,
        filteredLayer: LayerTree.Layer? = nil
    ) -> LayerTree.Layer.Contents? {
        var state = state
        if isClip { state.fullyTransparent = false }
        if !text.sections.isEmpty || !text.omittedSections.isEmpty {
            return makeTextSections(from: text, with: state, isClip: isClip, filteredLayer: filteredLayer)
        }
        let input = collectTextCharacters(for: text, with: state, reportMissingReferences: true, isClip: isClip)
        let chunks = makeTextChunks(input, with: state)
        var images = ColorGlyphCache()
        // SVG 2 §8.10: each run uses the entire text's box. Only measure it if a paint or filter needs it.
        var bounds: LayerTree.Rect??
        func textBounds() -> LayerTree.Rect? {
            if let bounds { return bounds }
            let measured = Self.makeTextBounds(for: chunks, builder: self)
            bounds = .some(measured)
            return measured
        }
        return makeTextContents(
            from: text,
            chunks: chunks,
            with: state,
            isClip: isClip,
            images: &images,
            textBounds: textBounds,
            filteredLayer: filteredLayer
        )
    }

    func makeTextContents(
        from text: DOM.Text,
        chunks: [TextChunk],
        with state: State,
        isClip: Bool,
        images: inout ColorGlyphCache,
        textBounds: () -> LayerTree.Rect?,
        filteredLayer: LayerTree.Layer? = nil
    ) -> LayerTree.Layer.Contents? {
        // Filter regions and paint servers share the layout used for drawing.
        // A second pass through shaping would charge for each character twice.
        #if canImport(CoreText)
        if state.writingMode != .horizontal {
            let contents = makeVerticalTextContents(
                chunks,
                for: text,
                isClip: isClip,
                images: &images,
                textBounds: textBounds
            )
            if contents != nil { filteredLayer?.textBounds = textBounds() }
            return contents
        }
        #endif

        var contents = [LayerTree.Layer.Contents]()
        for chunk in chunks {
            let shift = chunk.shift
            for run in chunk.runs {
                #if canImport(CoreText)
                let decorations = decorationGeometry(for: run, shift: shift, isClip: isClip)
                for geometry in decorations {
                    if let lines = decorationContents(geometry, on: \.behind, for: text, bounds: textBounds) {
                        contents.append(lines)
                    }
                }
                #endif
                if let runContents = makeTextRunContents(
                    run,
                    shift: shift,
                    isClip: isClip,
                    for: text,
                    images: &images,
                    bounds: textBounds
                ) {
                    contents.append(runContents)
                }
                #if canImport(CoreText)
                for geometry in decorations {
                    if let strike = decorationContents(geometry, on: \.inFront, for: text, bounds: textBounds) {
                        contents.append(strike)
                    }
                }
                #endif
            }
        }

        if !contents.isEmpty { filteredLayer?.textBounds = textBounds() }
        switch contents.count {
        case 0:
            return nil
        case 1:
            return contents[0]
        default:
            let layer = LayerTree.Layer()
            contents.forEach(layer.appendContents)
            return .layer(layer)
        }
    }

    // SwiftDraw fork change. A solid stroke needs outlines, but it has no paint server.
    // Measuring a mixed label here would flatten every curved guide a second time.
    func textPaintBounds(for state: State, _ bounds: () -> LayerTree.Rect?) -> LayerTree.Rect? {
        if case .url = resolveFallback(state.fill) { return bounds() }
        if state.strokeWidth > 0, case .url = resolveFallback(state.stroke) { return bounds() }
        return nil
    }

    /// A run moved by the `shift` of its chunk; nil when it draws nothing.
    private func makeTextRunContents(
        _ run: TextRunPlacement,
        shift: LayerTree.Float,
        isClip: Bool,
        for text: DOM.Text,
        images: inout ColorGlyphCache,
        bounds: () -> LayerTree.Rect?
    ) -> LayerTree.Layer.Contents? {
        // SVG 1.1 §11.6.2: a hidden run is not drawn, but keeps its advance
        guard run.state.visibility == .visible else { return nil }
        var state = run.state
        if isClip {
            state.fill = .color(.keyword(.white))
            state.fillOpacity = 1
            state.stroke = .color(.none)
        }
        let glyphs = run.glyphs?.map {
            PlacedGlyph(
                fontName: $0.fontName,
                fontSlot: $0.fontSlot,
                glyph: $0.glyph,
                position: LayerTree.Point($0.position.x + shift, $0.position.y),
                scaleX: $0.scaleX
            )
        }
        return makeTextRunContents(
            run.string,
            glyphs: glyphs,
            at: LayerTree.Point(run.origin.x + shift, run.origin.y),
            with: state,
            rotate: run.rotate,
            usesColorFont: run.usesColorFont,
            for: text,
            images: &images,
            bounds: bounds
        )
    }

    /// `rotate` of a glyph: clockwise in degrees about `point`
    static func makeRotation(_ degrees: LayerTree.Float, about point: LayerTree.Point) -> [LayerTree.Transform] {
        [
            .translate(tx: point.x, ty: point.y),
            .rotate(radians: degrees * .pi / 180),
            .translate(tx: -point.x, ty: -point.y),
        ]
    }

    /// SVG 2 §8.10 bounding box of text: the union of its glyph cells, each run's advance by its font's
    /// ascent and descent (as resvg and browsers measure it, not the ink of the glyphs). Hidden runs
    /// count too. nil when there is nothing to measure, or no CoreText to measure it with.
    // SwiftDraw fork change. Context paint measures the cells in the referencing use's space.
    func makeTextBounds(
        for text: DOM.Text,
        with state: State,
        projection: LayerTree.Transform.Matrix? = nil
    ) -> LayerTree.Rect? {
        let split = projection.map { ($0.a != 0 && $0.c != 0) || ($0.b != 0 && $0.d != 0) } ?? false
        if !text.sections.isEmpty || !text.omittedSections.isEmpty {
            // Ordinary clips and masks want local coordinates. Only a context paint supplies
            // an additional projection, applied after each cell turns with its path.
            return makeTextSectionBounds(
                from: text,
                with: state,
                projection: projection ?? .identity,
                splitBaselines: split
            )
        }
        let input = collectTextCharacters(for: text, with: state)
        let chunks = makeTextChunks(input, with: state, splitBaselines: split)
        return Self.makeTextBounds(for: chunks, builder: self, projection: projection)
    }

    static func makeTextBounds(
        for chunks: [TextChunk],
        builder: LayerTree.Builder,
        projection: LayerTree.Transform.Matrix? = nil,
        along path: TextBaseline? = nil
    ) -> LayerTree.Rect? {
        #if canImport(CoreText)
        var result: LayerTree.Rect?
        for chunk in chunks {
            if projection != nil, !SVGResourceBudget.spend(chunk.runs.count) { return nil }
            let shift = chunk.shift
            for run in chunk.runs {
                let attributes = builder.makeTextAttributes(with: run.state)
                let font = CGProvider.createFont(for: attributes).font
                let vertical = run.state.writingMode != .horizontal
                let ascent =
                    vertical ? browserAscent(of: font, attributes: attributes) : LayerTree.Float(CTFontGetAscent(font))
                let descent = LayerTree.Float(CTFontGetDescent(font))
                let origin = LayerTree.Point(run.origin.x + shift, run.origin.y)
                let offset =
                    vertical
                    ? verticalBaseline(font: font, attributes: attributes, shifts: run.state.baselineShifts).offset
                    : makeBaselineOffset(with: attributes, shifts: run.state.baselineShifts, face: font)
                if let path, let projection {
                    guard SVGResourceBudget.spend(run.pathCells.count) else { return nil }
                    for cell in run.pathCells {
                        guard
                            let placement = path.placement(
                                of: cell.origin,
                                midpoint: cell.origin.x + cell.advance / 2,
                                scaleX: 1,
                                shift: shift,
                                anchor: chunk.anchor,
                                baseline: offset,
                                rotation: run.rotate
                            )
                        else { continue }
                        let rect = LayerTree.Rect(x: 0, y: -ascent, width: cell.advance, height: ascent + descent)
                        let placed = rect.applying(placement.concatenated(projection))
                        result = result.map { $0.union(placed) } ?? placed
                    }
                    continue
                }
                let baseline = origin.y + offset
                let baselines = run.baselines ?? origin.y...origin.y
                let extent = run.horizontalExtent
                var cell = LayerTree.Rect(
                    x: extent.lowerBound + shift,
                    y: baselines.lowerBound + offset - ascent,
                    width: extent.upperBound - extent.lowerBound,
                    height: ascent + descent + (baselines.upperBound - baselines.lowerBound)
                )
                // Combine each cell's rotations with the projection before taking axis-aligned bounds.
                var placement = projection
                if vertical {
                    let turn = LayerTree.Transform.Matrix(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
                    placement = placement.map { turn.concatenated($0) } ?? turn
                }
                if run.rotate != 0 {
                    let rotation = makeRotation(run.rotate, about: LayerTree.Point(origin.x, baseline)).toMatrix()
                    placement = placement.map { rotation.concatenated($0) } ?? rotation
                }
                if let placement { cell = cell.applying(placement) }
                result = result.map { $0.union(cell) } ?? cell
            }
        }
        return result
        #else
        return nil
        #endif
    }

    /// One run of characters starting at `point` on the line, shifted to the baseline of its state.
    /// Its fill and stroke follow `paint-order`; `bounds` is the text's box for objectBoundingBox paint.
    /// - Parameter rotate: `rotate` of a single glyph, clockwise in degrees about its origin
    /// - Parameter glyphs: the run's glyphs placed one by one, on the line before the baseline shift;
    ///   nil draws `string` as text from `point`
    func makeTextRunContents(
        _ string: String,
        glyphs: [PlacedGlyph]? = nil,
        at point: LayerTree.Point,
        with state: State,
        rotate: LayerTree.Float = 0,
        usesColorFont: Bool = false,
        for text: DOM.Text? = nil,
        images: inout ColorGlyphCache,
        bounds: () -> LayerTree.Rect? = { nil }
    ) -> LayerTree.Layer.Contents? {
        // state already holds the cascaded font-family, font-size, font-weight, font-style and text-anchor
        let att = makeTextAttributes(with: state)
        let baseline = Self.makeBaselineOffset(with: att, shifts: state.baselineShifts)
        var point = point
        point.y += baseline
        let rotation = rotate == 0 ? [] : Self.makeRotation(rotate, about: point)
        let glyphRuns = glyphs.map { Self.makeGlyphRuns($0, attributes: att, baseline: baseline) }

        #if canImport(CoreText) && canImport(ImageIO)
        if usesColorFont {
            // Keep Core Text's visual order for natural runs, including right-to-left fallback faces.
            // Letter spacing, rotations or explicit positions already supplied the glyph origins.
            let runs =
                glyphRuns
                ?? Self.makeShapedText(string, with: att).map { run in
                    LayerTree.GlyphRun(
                        attributes: att,
                        fontName: run.fontName,
                        fontSlot: run.fontSlot,
                        glyphs: run.glyphs.map(\.glyph),
                        positions: run.glyphs.map { LayerTree.Point(point.x + $0.x, point.y - $0.y) }
                    )
                }
            let font = CGProvider.createFont(for: att)
            let layer = LayerTree.Layer()
            layer.transform = rotation
            for run in runs {
                do {
                    if let color = try makeColorGlyphLayer(
                        for: run,
                        face: font.face(named: run.fontName, index: run.fontSlot),
                        images: &images
                    ) {
                        layer.appendContents(.layer(color))
                    } else if needsOutlines(for: state), let outline = CGProvider.createGlyphPath(from: run) {
                        var paint = state
                        paint.fillRule = .nonzero
                        let content = makeShapeContents(
                            from: .path(outline.makePath()),
                            with: paint,
                            boundingBox: textPaintBounds(for: paint, bounds)
                        )
                        if let text {
                            layer.appendContents(makePaintedContents(content, for: text, with: paint))
                        } else {
                            layer.appendContents(content)
                        }
                    } else {
                        layer.appendContents(.glyphs(run))
                    }
                } catch {
                    state.reportMissingLabel("Could not draw a color glyph run.")
                    return nil
                }
            }
            return .layer(layer)
        }
        #endif

        #if canImport(CoreText)
        // text painted with a paint server or a stroke is drawn as its glyph outlines, through the
        // shape pipeline, so it gets gradients, patterns, strokes and the text's bounding box for free
        if needsOutlines(for: state),
            let outlines = glyphRuns.map(Self.makeGlyphOutlines)
                ?? CGProvider().createPath(from: string, at: point, with: att)
        {
            var state = state
            // glyph outlines are designed for nonzero; fill-rule does not apply to text in browsers
            state.fillRule = .nonzero
            // the outlines are turned rather than drawn in a turned layer: the paint stays in the
            // text's user space, where the text's bounding box is
            var path = outlines.makePath()
            if !rotation.isEmpty {
                path = path.applying(matrix: rotation.toMatrix())
            }
            let shape = LayerTree.Shape.path(path)
            let contents = makeShapeContents(
                from: shape,
                with: state,
                boundingBox: textPaintBounds(for: state, bounds)
            )
            guard let text else { return contents }
            return makePaintedContents(contents, for: text, with: state)
        }
        #endif
        let contents: LayerTree.Layer.Contents
        if let glyphRuns {
            guard !glyphRuns.isEmpty else { return nil }
            if glyphRuns.count == 1 {
                contents = .glyphs(glyphRuns[0])
            } else {
                let layer = LayerTree.Layer()
                glyphRuns.forEach { layer.appendContents(.glyphs($0)) }
                contents = .layer(layer)
            }
        } else {
            contents = .text(string, point, att)
        }
        guard !rotation.isEmpty else { return contents }
        let layer = LayerTree.Layer()
        layer.transform = rotation
        layer.appendContents(contents)
        return .layer(layer)
    }

    /// Placed glyphs in runs of one face, shifted to the baseline
    static func makeGlyphRuns(
        _ glyphs: [PlacedGlyph],
        attributes: LayerTree.TextAttributes,
        baseline: LayerTree.Float
    ) -> [LayerTree.GlyphRun] {
        var runs = [LayerTree.GlyphRun]()
        for glyph in glyphs {
            let position = LayerTree.Point(glyph.position.x, glyph.position.y + baseline)
            if let last = runs.last, last.fontName == glyph.fontName, last.fontSlot == glyph.fontSlot,
                last.scaleX == glyph.scaleX
            {
                runs[runs.count - 1].glyphs.append(glyph.glyph)
                runs[runs.count - 1].positions.append(position)
            } else {
                runs.append(
                    LayerTree.GlyphRun(
                        attributes: attributes,
                        fontName: glyph.fontName,
                        fontSlot: glyph.fontSlot,
                        glyphs: [glyph.glyph],
                        positions: [position],
                        scaleX: glyph.scaleX
                    )
                )
            }
        }
        return runs
    }

    #if canImport(CoreText)
    static func makeGlyphOutlines(_ runs: [LayerTree.GlyphRun]) -> CGPath? {
        let path = CGMutablePath()
        for run in runs {
            if let outline = CGProvider.createGlyphPath(from: run) {
                path.addPath(outline)
            }
        }
        return path
    }
    #endif

    static func makeXOffset(width: Double, anchor: DOM.TextAnchor) -> LayerTree.Float {
        switch anchor {
        case .start:
            return 0
        case .middle:
            return LayerTree.Float(-width / 2)
        case .end:
            return LayerTree.Float(-width)
        }
    }

    /// SwiftDraw fork change. SVG 1.1 §10.9.2 and CSS Inline 3 §4.2.3 use the parent font's
    /// script offsets. Store the resulting length once so a descendant can change its face or
    /// size without moving an outer shift. Only the scalar travels with the run.
    func resolveScriptShift(_ shift: DOM.BaselineShift, inheriting parent: State) -> DOM.BaselineShift {
        guard shift == .sub || shift == .super else { return shift }
        let size = parent.fontSize
        guard size.isFinite, size > 0 else { return .baseline }
        #if canImport(CoreText)
        // A span may force a font lookup even if it has no characters of its own.
        guard SVGResourceBudget.spend(256), Self.admitFamilies(parent.fontFamily),
            let font = scriptFont(of: parent)
        else { return .baseline }
        let amount = Self.makeBaselineShift(shift, font: font, fontSize: size)
        if amount.isFinite { return .length(.absolute(amount)) }
        #endif
        // CSS fallback for unavailable or unusable metrics.
        return .length(.absolute(shift == .sub ? -size * 0.2 : size / 3))
    }

    #if canImport(CoreText)
    /// OS/2 needs only the first available face. Resolve local sources outside the
    /// font lookup lock and leave unused fallback families (including data URLs) alone.
    private func scriptFont(of state: State) -> CTFont? {
        fonts.firstFace(
            in: state.fontFamily,
            weight: state.fontWeight,
            style: state.fontStyle,
            size: 1,
            lookupCost: 128
        )?.0
    }

    /// The advance width of `text` in the font of `attributes`, kerned
    static func makeAdvance(for text: String, with attributes: LayerTree.TextAttributes) -> LayerTree.Float {
        let font = CGProvider.createFont(for: attributes)
        return LayerTree.Float(
            text.toWidth(
                font: font.font,
                rightToLeft: attributes.direction == .rtl,
                bidi: attributes.unicodeBidi,
                language: attributes.language,
                subsets: font.subsets,
                synthesis: font.synthesis(for:)
            )
        )
    }

    static func makeBaselineOffset(
        with attributes: LayerTree.TextAttributes,
        shifts: [BaselineShiftEntry] = [],
        face: CTFont? = nil,
        verticalAscent: LayerTree.Float? = nil
    ) -> LayerTree.Float {
        let baseline: DOM.TextBaseline
        switch attributes.baseline {
        case .auto, .inherit: baseline = verticalAscent == nil ? .alphabetic : .central
        default: baseline = attributes.baseline
        }
        // Script keywords have already been resolved against the parent.
        let adjustment = lengthOffset(shifts)
        if baseline == .alphabetic { return adjustment }
        let font = face ?? CGProvider.createFont(for: attributes).font
        return makeYOffset(font: font, baseline: baseline, ascent: verticalAscent) + adjustment
    }

    /// The parent supplies the OS/2 offsets for `sub` and `super`. Relative lengths and
    /// percentages retain the font size of the element where they were declared.
    static func makeBaselineShift(
        _ shift: DOM.BaselineShift,
        font: CTFont,
        fontSize: LayerTree.Float
    ) -> LayerTree.Float {
        switch shift {
        case .baseline, .inherit:
            return 0
        case .sub:
            return -(makeScriptOffsets(font: font, fontSize: fontSize)?.sub ?? fontSize * 0.2)
        case .super:
            return makeScriptOffsets(font: font, fontSize: fontSize)?.super ?? fontSize / 3
        case .length(let length):
            return shiftLength(length, at: fontSize)
        }
    }

    /// `ySubscriptYOffset` and `ySuperscriptYOffset` of the font's OS/2 table, at `fontSize`
    static func makeScriptOffsets(
        font: CTFont,
        fontSize: LayerTree.Float
    ) -> (sub: LayerTree.Float, super: LayerTree.Float)? {
        guard let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []) as Data?,
            table.count >= 26
        else { return nil }
        func int16(_ offset: Int) -> LayerTree.Float {
            let index = table.startIndex + offset
            return LayerTree.Float(Int16(bitPattern: UInt16(table[index]) << 8 | UInt16(table[index + 1])))
        }
        let unitsPerEm = LayerTree.Float(CTFontGetUnitsPerEm(font))
        guard unitsPerEm > 0 else { return nil }
        return (int16(16) / unitsPerEm * fontSize, int16(24) / unitsPerEm * fontSize)
    }
    #else
    static func makeAdvance(for text: String, with attributes: LayerTree.TextAttributes) -> LayerTree.Float {
        0
    }

    static func makeBaselineOffset(
        with attributes: LayerTree.TextAttributes,
        shifts: [BaselineShiftEntry] = []
    ) -> LayerTree.Float {
        lengthOffset(shifts)
    }
    #endif

    // SwiftDraw fork change. The cascade has already converted document units
    // to absolute shifts. Percentages refer to the declaring span's font size.
    private static func shiftLength(_ length: DOM.DashLength, at size: LayerTree.Float) -> LayerTree.Float {
        resolve(length, font: .init(size: size), viewportDiagonal: size, document: .init()) ?? 0
    }

    /// Shared by coordinate validation, rendering and bounds. Each entry uses the
    /// size of the span declaring it, even inside a differently sized descendant.
    private static func lengthOffset(_ shifts: [BaselineShiftEntry]) -> LayerTree.Float {
        shifts.reduce(0) { offset, entry in
            switch entry.shift {
            case .length(let length):
                offset - shiftLength(length, at: entry.fontSize)
            case .baseline, .inherit, .sub, .super: offset
            }
        }
    }

    #if canImport(CoreText)
    static func makeOffset(for text: String, with attributes: LayerTree.TextAttributes) -> LayerTree.Size {
        let font = CGProvider.createFont(for: attributes)
        let width = text.toWidth(
            font: font.font,
            rightToLeft: attributes.direction == .rtl,
            bidi: attributes.unicodeBidi,
            language: attributes.language,
            subsets: font.subsets,
            synthesis: font.synthesis(for:)
        )
        return LayerTree.Size(
            makeXOffset(width: width, anchor: attributes.anchor),
            makeYOffset(font: font.font, baseline: attributes.baseline)
        )
    }

    /// How far down the glyphs move so that `baseline` of the font sits on the text's `y`, from the
    /// font's ascent, descent and x-height, as resvg and browsers derive the baselines a font does
    /// not list (CSS Inline 3 §4.2).
    static func makeYOffset(
        font: CTFont,
        baseline: DOM.TextBaseline,
        ascent suppliedAscent: LayerTree.Float? = nil
    ) -> LayerTree.Float {
        let ascent = suppliedAscent ?? LayerTree.Float(CTFontGetAscent(font))
        let descent = LayerTree.Float(CTFontGetDescent(font))
        switch baseline {
        case .auto, .alphabetic, .inherit:
            return 0
        case .textBeforeEdge:
            return ascent
        case .textAfterEdge, .ideographic:
            return -descent
        case .central:
            // the middle of the em box
            return (ascent - descent) / 2
        case .middle:
            return LayerTree.Float(CTFontGetXHeight(font)) / 2
        case .hanging:
            return ascent * 0.8
        case .mathematical:
            return ascent * 0.5
        }
    }
    #else
    static func makeOffset(for text: String, with attributes: LayerTree.TextAttributes) -> LayerTree.Size {
        return .zero
    }
    #endif

}

extension DOM.FontFamily {

    var fontName: String {
        switch self {
        case .name(let s):
            return s
        case .keyword(.serif):
            return "Times"
        case .keyword(.sansSerif):
            return "Helvetica"
        case .keyword(.systemUI):
            return name
        case .keyword(.monospace):
            return "Courier"
        case .keyword(.fantasy):
            return "Papyrus"
        case .keyword(.cursive):
            return "Apple Chancery"
        }
    }
}
