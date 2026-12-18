// SwiftDraw fork • Decorations on SVG text. See LICENSE.txt.

import SwiftDrawDOM
#if canImport(CoreText)
import CoreText
#endif

extension LayerTree.Builder.State {
    /// SVG 2 §11.11. Capture at most three paints, one per distinct line. A child
    /// declaring an underline takes ownership of that line only, so a strike can
    /// retain the parent's font and paint. Snapshots never retain ancestors.
    mutating func captureDecorationPaint() {
        for index in decorationPaints.indices {
            decorationPaints[index].decorationLines.subtract(decorationLines)
        }
        decorationPaints.removeAll { $0.decorationLines.isEmpty }
        var snapshot = self
        snapshot.decorationPaints = []
        decorationPaints.append(snapshot)
        decorationLines = []
    }

    /// SVG 2 lets `opacity` apply to spans. They have no compositing layer, so it goes into every paint. Only
    /// where a span overlaps itself does this differ from a group.
    func applyingSpanOpacity() -> Self {
        guard spanOpacity != 1 else { return self }
        var state = self
        state.spanOpacity = 1
        state.fillOpacity *= spanOpacity
        state.strokeOpacity *= spanOpacity
        state.decorationPaints = decorationPaints.map {
            var paint = $0
            paint.spanOpacity = spanOpacity
            return paint.applyingSpanOpacity()
        }
        return state
    }
}

extension LayerTree.Builder {
    #if canImport(CoreText)
    struct TextDecorationGeometry {
        let state: State
        let thickness: LayerTree.Float
        let ascent: LayerTree.Float
        let behind = LayerTree.Path()
        let inFront = LayerTree.Path()

        /// The widths and baseline-relative offsets are in user units. Project a whole
        /// straight run or individual cells on a curve through the same local geometry.
        func append(width: LayerTree.Float, transform: LayerTree.Transform.Matrix) {
            guard width.isFinite, width > 0, SVGResourceBudget.spend(16) else { return }
            func line(_ y: LayerTree.Float, into path: LayerTree.Path) {
                path.move(to: transform.transform(point: .init(0, y)))
                path.line(to: transform.transform(point: .init(width, y)))
                path.line(to: transform.transform(point: .init(width, y + thickness)))
                path.line(to: transform.transform(point: .init(0, y + thickness)))
                path.close()
            }
            if state.decorationLines.contains(.underline) { line(1.5 * thickness, into: behind) }
            if state.decorationLines.contains(.overline) { line(thickness - ascent, into: behind) }
            if state.decorationLines.contains(.lineThrough) { line(-0.375 * ascent, into: inFront) }
        }
    }

    func decorationGeometry(for run: TextRunPlacement, isClip: Bool) -> [TextDecorationGeometry] {
        guard !isClip, run.state.visibility == .visible, !run.state.decorationPaints.isEmpty else { return [] }
        return run.state.decorationPaints.compactMap { source in
            guard source.fontSize.isFinite, source.fontSize > 0 else { return nil }
            var decorated = source
            decorated.fontUsage = run.state.fontUsage
            let attributes = makeTextAttributes(with: decorated)
            let font = CGProvider.createCTFont(for: attributes)
            let ascent = Self.browserAscent(of: font, attributes: attributes)
            return TextDecorationGeometry(state: source, thickness: source.fontSize / 20, ascent: ascent)
        }
    }

    func decorationGeometry(
        for run: TextRunPlacement,
        shift: LayerTree.Float,
        isClip: Bool
    ) -> [TextDecorationGeometry] {
        let geometry = decorationGeometry(for: run, isClip: isClip)
        guard !geometry.isEmpty else { return [] }
        let baseline = Self.makeBaselineOffset(
            with: makeTextAttributes(with: run.state),
            shifts: run.state.baselineShifts
        )
        let translation = LayerTree.Transform.translate(tx: run.origin.x + shift, ty: run.origin.y + baseline)
        let transform = LayerTree.Transform.rotate(radians: run.rotate * .pi / 180).toMatrix()
            .concatenated(translation.toMatrix())
        geometry.forEach { $0.append(width: run.advance, transform: transform) }
        return geometry
    }

    func decorationContents(
        _ geometry: TextDecorationGeometry,
        on side: KeyPath<TextDecorationGeometry, LayerTree.Path>,
        for text: DOM.GraphicsElement,
        bounds: () -> LayerTree.Rect? = { nil }
    ) -> LayerTree.Layer.Contents? {
        let path = geometry[keyPath: side]
        guard !path.segments.isEmpty else { return nil }
        let box = textPaintBounds(for: geometry.state, bounds)
        let paint = makeShapeContents(from: .path(path), with: geometry.state, boundingBox: box)
        return makePaintedContents(paint, for: text, with: geometry.state)
    }
    #endif
}
