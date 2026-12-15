//
//  LayerTree.Builder.TextPath.swift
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
//

// SwiftDraw fork change. Lay out runs on open and closed paths.

import SwiftDrawDOM
import Foundation
#if canImport(CoreText)
import CoreText
#endif

// SVG 1.1 §10.13 text on a path: each glyph is placed at the point on the path at the midpoint of
// its advance, rotated to the path's direction there. A single closed subpath permits one turn around
// the starting point. Open paths hide glyphs past either endpoint.

extension LayerTree.Builder {

    /// The path text is laid out along: SVG 2 `path`, else the shape `href` references, in the user
    /// space of the `<text>` (with the referenced element's own `transform` applied).
    func makeTextPathGeometry(for textPath: DOM.TextPath) -> LayerTree.Path? {
        resolveTextPath(textPath)?.path
    }

    private func resolveTextPath(
        _ textPath: DOM.TextPath,
        measuring: Bool = false
    ) -> (path: LayerTree.Path, calibration: LayerTree.Float?)? {
        if let path = textPath.path, !path.segments.isEmpty, let geometry = try? Self.createPath(from: path) {
            return (geometry, nil)
        }
        guard let reference = textPath.href, reference.absoluteString.hasPrefix("#"),
            let id = reference.fragmentID,
            measuring || SVGResourceBudget.consume(.references, 1),
            let element = svg.firstGraphicsElement(with: id),
            let shape = Self.makeShape(from: element),
            !measuring || SVGResourceBudget.spend(shape.geometryWork)
        else { return nil }

        let path = shape.equivalentPath
        let transform = createTransforms(from: DOM.presentationAttributes(for: element, styles: svg.styles))
        guard !transform.isEmpty else { return (path, element.pathLength) }
        return (path.applying(matrix: transform.toMatrix()), element.pathLength)
    }

    /// The distance along the path the text starts at, before `text-anchor` shifts it
    static func makeStartOffset(
        _ offset: DOM.TextPath.Offset?,
        pathLength: LayerTree.Float,
        calibration: LayerTree.Float? = nil
    ) -> LayerTree.Float {
        switch offset {
        case .length(let length):
            // SVG 2 §9.6.1. Authored pathLength calibrates lengths but not percentages.
            // Preserve zero explicitly so an infinite scale cannot produce NaN.
            guard let calibration, calibration >= 0, length != 0 else { return length }
            if calibration == 0 { return length < 0 ? -.infinity : .infinity }
            return LayerTree.Float(Double(length) * Double(pathLength) / Double(calibration))
        case .percentage(let percent):
            return LayerTree.Float(percent) / 100 * pathLength
        case nil:
            return 0
        }
    }

    /// Where a glyph goes: about its own origin on the baseline (y down), shifted by `dy`
    /// perpendicular to the path, it is centred on the point at `midpoint` along the path and turned
    /// to the path's direction there. nil when the midpoint is off either end of the path.
    static func makeGlyphTransform(
        midpoint: LayerTree.Float,
        advance: LayerTree.Float,
        dy: LayerTree.Float = 0,
        along measure: LayerTree.Path.Measure,
        side: DOM.TextPath.Side = .left
    ) -> LayerTree.Transform.Matrix? {
        // SVG 2 side="right": the path is traced from its end, so the text sits on its other side
        let distance = side == .right ? measure.length - midpoint : midpoint
        guard midpoint >= 0, midpoint <= measure.length,
            let (point, tangent) = measure.position(at: distance)
        else { return nil }
        let angle = side == .right ? tangent + .pi : tangent

        return LayerTree.Transform.translate(tx: -advance / 2, ty: dy).toMatrix()
            .concatenated(LayerTree.Transform.rotate(radians: angle).toMatrix())
            .concatenated(LayerTree.Transform.translate(tx: point.x, ty: point.y).toMatrix())
    }

    /// SVG 2 §11.5.2, “Position on path”. Only a path with a single closed
    /// subpath wraps. An open line ending back at its start remains open.
    struct TextPathLayout {
        private let length: LayerTree.Float
        private let offset: LayerTree.Float
        let wraps: Bool

        init(path: LayerTree.Path, measure: LayerTree.Path.Measure, offset: LayerTree.Float) {
            self.length = measure.length
            self.wraps =
                measure.length > 0 && measure.length.isFinite && offset.isFinite
                && measure.subpaths == 1 && path.segments.last == .close
                && !path.segments.dropLast().contains(.close)
            // Reduce large offsets once so adding small glyph advances preserves precision.
            self.offset = self.wraps ? offset.truncatingRemainder(dividingBy: measure.length) : offset
        }

        /// A following straight span starts at the path's endpoint. For a
        /// closed loop, startOffset moves the seam and hence this endpoint.
        func endpoint(side: DOM.TextPath.Side) -> LayerTree.Float {
            let end = wraps ? wrapped(0) : length
            return side == .right ? length - end : end
        }

        func distance(
            midpoint: LayerTree.Float,
            shift: LayerTree.Float,
            anchor: DOM.TextAnchor
        ) -> LayerTree.Float? {
            guard wraps else { return offset + shift + midpoint }
            let local = shift + midpoint
            switch anchor {
            case .start: guard local >= 0, local <= length else { return nil }
            case .middle: guard abs(local) <= length / 2 else { return nil }
            case .end: guard local >= -length, local <= 0 else { return nil }
            }
            return wrapped(local)
        }

        private func wrapped(_ local: LayerTree.Float) -> LayerTree.Float {
            // Add in Double to avoid overflowing Float on very long paths.
            let period = Double(length)
            let value = (Double(offset) + Double(local)).truncatingRemainder(dividingBy: period)
            return LayerTree.Float(value < 0 ? value + period : value)
        }
    }

    // SwiftDraw fork change. Drawing and measurement share one section layout.
    // Only drawing resolves paints, creates layers or reports missing content.
    private enum TextSectionPlacement {
        case inline(DOM.Text)
        case path(DOM.TextPath, TextBaseline)

        var baseline: TextBaseline? {
            if case .path(_, let baseline) = self { return baseline }
            return nil
        }
    }

    func makeTextSections(
        from text: DOM.Text,
        with state: State,
        isClip: Bool,
        filteredLayer: LayerTree.Layer?
    ) -> LayerTree.Layer.Contents? {
        var images = ColorGlyphCache()
        let layer = LayerTree.Layer()
        var bounds: LayerTree.Rect??
        let success = visitTextSections(from: text, with: state, isClip: isClip) { section, sectionState, chunks in
            // SVG 2 §11.2. The gradient cannot restart at the next span or at the end of a path.
            // Reuse the current layout for a single section. For a mixed label, measure once
            // on demand and release each flattened guide before moving to the next.
            func textBounds() -> LayerTree.Rect? {
                if let bounds { return bounds }
                let measured =
                    text.sections.count == 1
                    ? Self.makeTextBounds(for: chunks, builder: self, projection: .identity, along: section.baseline)
                    : makeTextSectionBounds(from: text, with: state, projection: .identity, splitBaselines: false)
                bounds = .some(measured)
                return measured
            }
            switch section {
            case .inline(let part):
                if let contents = makeTextContents(
                    from: part,
                    chunks: chunks,
                    with: sectionState,
                    isClip: isClip,
                    images: &images,
                    textBounds: textBounds
                ) {
                    layer.appendContents(contents)
                }
            #if canImport(CoreText)
            case .path(let path, let baseline):
                for chunk in chunks {
                    guard
                        drawProjectedText(
                            chunk,
                            on: path,
                            along: baseline,
                            into: layer,
                            isClip: isClip,
                            images: &images,
                            textBounds: textBounds
                        )
                    else { return false }
                }
            #else
            case .path: return false
            #endif
            }
            if !layer.contents.isEmpty { filteredLayer?.textBounds = textBounds() }
            return true
        }
        return success && !layer.contents.isEmpty ? .layer(layer) : nil
    }

    func makeTextSectionBounds(
        from text: DOM.Text,
        with state: State,
        projection: LayerTree.Transform.Matrix,
        splitBaselines: Bool
    ) -> LayerTree.Rect? {
        #if canImport(CoreText)
        var result: LayerTree.Rect?
        var quiet = state
        quiet.fullyTransparent = true
        let success = visitTextSections(
            from: text,
            with: quiet,
            isClip: false,
            measuring: true,
            splitBaselines: splitBaselines
        ) { section, _, chunks in
            if let rect = Self.makeTextBounds(
                for: chunks,
                builder: self,
                projection: projection,
                along: section.baseline
            ) {
                result = result.map { $0.union(rect) } ?? rect
            }
            return SVGResourceBudget.spend(0)
        }
        return success ? result : nil
        #else
        return nil
        #endif
    }

    /// SVG 2 §11.8.3. Paths and straight sections share the enclosing lists of positions, but
    /// each path establishes a fresh baseline. Ordinary text after a path starts at its endpoint.
    private func visitTextSections(
        from text: DOM.Text,
        with state: State,
        isClip: Bool,
        measuring: Bool = false,
        splitBaselines: Bool = false,
        visit: (TextSectionPlacement, State, [TextChunk]) -> Bool
    ) -> Bool {
        let cursor = TextPositionCursor(text)
        var continuation: LayerTree.Point?
        var pathY: LayerTree.Float = 0
        func style(for section: DOM.Text.Section) -> State {
            switch section {
            case .inline: state
            case .path(let path): textChildState(for: path, inheriting: state, isClip: isClip)
            }
        }

        // Missing geometry and empty references were excluded from the position
        // lists. Resolve their visibility only when this label is selected.
        for section in (measuring ? [] : text.omittedSections) {
            guard SVGResourceBudget.spend() else { return false }
            let sectionState = style(for: section)
            guard sectionState.display != .none else { continue }
            let input = collectTextCharacters(
                for: DOM.Text(runs: section.runs),
                with: sectionState,
                reportMissingReferences: true,
                isClip: isClip
            )
            if case .path = section, input.hasVisibleText, SVGResourceBudget.spend(0) {
                sectionState.reportMissingLabel("Missing SVG text path geometry")
            }
        }
        for section in text.sections {
            guard SVGResourceBudget.spend() else { return false }
            let sectionState = style(for: section)
            guard sectionState.display != .none else { continue }

            let part = DOM.Text(runs: section.runs)
            if text.sections.count == 1 {
                part.textLength = text.textLength
                part.lengthAdjust = text.lengthAdjust
            }
            if case .path(let path) = section, let length = path.textLength {
                part.textLength = length
                part.lengthAdjust = path.lengthAdjust
            }
            // The collector counts only addressable code points and carries
            // any trailing shifts inside a cluster to the next section.
            let endpoint: LayerTree.Point? = if case .inline = section { continuation } else { nil }
            let input = collectTextCharacters(
                for: part,
                with: sectionState,
                reportMissingReferences: !measuring,
                isClip: isClip,
                cursor: cursor,
                continuation: endpoint
            )

            guard !input.characters.isEmpty else { continue }
            switch section {
            case .inline:
                pathY = 0
                let chunks = makeTextChunks(input, with: sectionState, splitBaselines: splitBaselines)
                guard visit(.inline(part), sectionState, chunks) else { return false }
            case .path(let path):
                // Running out of measurement steps leaves the whole label unknown. Skipping
                // just this section could clip away letters that will still be drawn.
                if measuring, !measurement.spend() { return false }
                guard let geometry = resolveTextPath(path, measuring: measuring) else {
                    if !measuring, input.hasVisibleText, SVGResourceBudget.spend(0) {
                        sectionState.reportMissingLabel("Unresolved SVG text path")
                    }
                    continuation = nil
                    continue
                }
                // A drawing can use sub-unit coordinates inside a scaled group. Limit the
                // chord length relative to the glyphs as well as in user-space units.
                let flatness = min(1, max(0.000001, sectionState.fontSize / 24))
                let measure = LayerTree.Path.Measure(geometry.path, flatness: flatness)
                guard measure.length.isFinite, measure.length > 0 else { continue }
                let start = Self.makeStartOffset(
                    path.startOffset,
                    pathLength: measure.length,
                    calibration: geometry.calibration
                )
                let side = path.side ?? .left
                let layout = TextPathLayout(path: geometry.path, measure: measure, offset: start)
                continuation = measure.position(at: layout.endpoint(side: side))?.point
                guard start.isFinite else { continue }
                #if canImport(CoreText)
                let baseline = TextBaseline.path(measure, side: side, layout: layout)
                let chunks = makeTextChunks(
                    input,
                    with: sectionState,
                    onPath: true,
                    initialY: pathY,
                    pathCellsOnly: measuring
                )
                pathY = chunks.last?.finalY ?? pathY
                guard visit(.path(path, baseline), sectionState, chunks) else { return false }
                #endif
            }
        }
        return true
    }

    #if canImport(CoreText)
    func makeVerticalTextContents(
        _ chunks: [TextChunk],
        for text: DOM.Text,
        isClip: Bool,
        images: inout ColorGlyphCache,
        textBounds: () -> LayerTree.Rect?
    ) -> LayerTree.Layer.Contents? {
        let layer = LayerTree.Layer()
        for chunk in chunks {
            guard
                drawProjectedText(
                    chunk,
                    on: text,
                    along: .vertical,
                    into: layer,
                    isClip: isClip,
                    images: &images,
                    textBounds: textBounds
                )
            else { return nil }
        }
        return layer.contents.isEmpty ? nil : .layer(layer)
    }

    #endif

    enum TextBaseline {
        case vertical
        case path(LayerTree.Path.Measure, side: DOM.TextPath.Side, layout: TextPathLayout)

        func placement(
            of position: LayerTree.Point,
            midpoint: LayerTree.Float,
            scaleX: LayerTree.Float,
            shift: LayerTree.Float,
            anchor: DOM.TextAnchor,
            baseline: LayerTree.Float,
            rotation: LayerTree.Float
        ) -> LayerTree.Transform.Matrix? {
            guard scaleX.isFinite, scaleX > 0 else { return nil }
            let frame: LayerTree.Transform.Matrix
            switch self {
            case .vertical:
                frame = .init(
                    a: 0,
                    b: 1,
                    c: -1,
                    d: 0,
                    tx: -position.y - baseline,
                    ty: position.x + shift
                )
            case .path(let measure, let side, let layout):
                guard
                    let distance = layout.distance(midpoint: midpoint, shift: shift, anchor: anchor),
                    let transform = LayerTree.Builder.makeGlyphTransform(
                        midpoint: distance,
                        advance: (midpoint - position.x) * 2,
                        dy: position.y + baseline,
                        along: measure,
                        side: side
                    )
                else { return nil }
                frame = transform
            }
            return LayerTree.Transform.scale(sx: scaleX, sy: 1).toMatrix()
                .concatenated(LayerTree.Transform.rotate(radians: rotation * .pi / 180).toMatrix())
                .concatenated(frame)
        }
    }

    #if canImport(CoreText)
    /// Alternating CJK, Latin and emoji commonly revisit the same fallback faces.
    /// Retain the outline counter for each face within this run.
    private final class ProjectedFace {
        struct Key: Hashable {
            let name: String
            let slot: Int?
        }

        let font: CTFont
        var writer: GlyphOutlineWriter
        #if canImport(ImageIO)
        let usesColorGlyphs: Bool
        #endif

        init(key: Key, in cascade: CGProvider.SyntheticFont) {
            let face = cascade.face(named: key.name, index: key.slot)
            self.font = face
            self.writer = GlyphOutlineWriter(face: face, synthesis: cascade.synthesis(for: face, index: key.slot))
            #if canImport(ImageIO)
            self.usesColorGlyphs = CTFontGetSymbolicTraits(face).contains(.traitColorGlyphs)
            #endif
        }
    }

    /// Reuse straight text's shaping, span positions, spacing and fitting. Only the final
    /// projection of each cluster and its baseline varies with the line's geometry.
    private func drawProjectedText(
        _ chunk: TextChunk,
        on text: DOM.GraphicsElement,
        along baseline: TextBaseline,
        into layer: LayerTree.Layer,
        isClip: Bool,
        images: inout ColorGlyphCache,
        textBounds: () -> LayerTree.Rect?
    ) -> Bool {
        let shift = chunk.shift
        for run in chunk.runs where run.state.visibility == .visible {
            guard let glyphs = run.glyphs, !glyphs.isEmpty else { continue }
            var state = run.state
            if isClip {
                state.fill = .color(.keyword(.white))
                state.fillOpacity = 1
                state.stroke = .color(.none)
            }
            state.fillRule = .nonzero
            let attributes = makeTextAttributes(with: state)
            let font = CGProvider.createFont(for: attributes)
            let metrics: (offset: LayerTree.Float, center: LayerTree.Float)
            if state.writingMode == .horizontal {
                metrics = (Self.makeBaselineOffset(with: attributes, shifts: state.baselineShifts, face: font.font), 0)
            } else {
                metrics = Self.verticalBaseline(font: font.font, attributes: attributes, shifts: state.baselineShifts)
            }
            let decorations = decorationGeometry(for: run, isClip: isClip)
            let ink = decorations.isEmpty ? layer : LayerTree.Layer()
            var decoratedMidpoint: LayerTree.Float?
            var faces = [ProjectedFace.Key: ProjectedFace]()
            var outlines = CGMutablePath()

            func flush() {
                guard !outlines.isEmpty else { return }
                let shape = makeShapeContents(
                    from: .path(outlines.makePath()),
                    with: state,
                    boundingBox: textPaintBounds(for: state, textBounds)
                )
                ink.appendContents(makePaintedContents(shape, for: text, with: state))
                outlines = CGMutablePath()
            }

            for glyph in glyphs {
                guard
                    let midpoint = glyph.pathMidpoint,
                    var m = baseline.placement(
                        of: glyph.position,
                        midpoint: midpoint,
                        scaleX: glyph.scaleX,
                        shift: shift,
                        anchor: chunk.anchor,
                        baseline: metrics.offset,
                        rotation: run.rotate
                    )
                else { continue }
                if !decorations.isEmpty, midpoint != decoratedMidpoint {
                    decorations.forEach {
                        $0.append(width: (midpoint - glyph.position.x) * 2 / glyph.scaleX, transform: m)
                    }
                    decoratedMidpoint = midpoint
                }
                let face: ProjectedFace
                let key = ProjectedFace.Key(name: glyph.fontName, slot: glyph.fontSlot)
                if let cached = faces[key] {
                    face = cached
                } else {
                    face = ProjectedFace(key: key, in: font)
                    if faces.count == 16 { faces.removeAll(keepingCapacity: true) }
                    faces[key] = face
                }
                if let origin = glyph.uprightOrigin {
                    let upright = LayerTree.Transform.Matrix(
                        a: 0,
                        b: -1,
                        c: 1,
                        d: 0,
                        tx: origin.x,
                        ty: origin.y - metrics.center
                    )
                    m = upright.concatenated(m)
                }
                #if canImport(ImageIO)
                if run.usesColorFont, face.usesColorGlyphs {
                    flush()
                    let placed = LayerTree.GlyphRun(
                        attributes: attributes,
                        fontName: glyph.fontName,
                        fontSlot: glyph.fontSlot,
                        glyphs: [glyph.glyph],
                        positions: [.zero]
                    )
                    do {
                        if let image = try makeColorGlyphLayer(
                            for: placed,
                            face: face.font,
                            images: &images
                        ) {
                            image.transform = [.matrix(m)]
                            ink.appendContents(.layer(image))
                        }
                    } catch {
                        state.reportMissingLabel("Could not place an SVG color glyph")
                        return false
                    }
                    continue
                }
                #endif
                let transform = CGAffineTransform(
                    a: CGFloat(m.a),
                    b: CGFloat(m.b),
                    c: CGFloat(m.c),
                    d: CGFloat(m.d),
                    tx: CGFloat(m.tx),
                    ty: CGFloat(m.ty)
                )
                guard face.writer.append(glyph.glyph, transform: transform, to: outlines) else { return false }
            }
            flush()
            if !decorations.isEmpty {
                for geometry in decorations {
                    if let lines = decorationContents(geometry, on: \.behind, for: text, bounds: textBounds) {
                        layer.appendContents(lines)
                    }
                }
                ink.contents.forEach(layer.appendContents)
                for geometry in decorations {
                    if let strike = decorationContents(geometry, on: \.inFront, for: text, bounds: textBounds) {
                        layer.appendContents(strike)
                    }
                }
            }
        }
        return true
    }
    #endif
}
