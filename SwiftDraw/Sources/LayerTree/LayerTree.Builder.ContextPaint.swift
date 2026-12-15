// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

extension LayerTree {
    /// A use or a marker placement and the shapes that sample its paint share an
    /// identity. Two equal boxes can still be in different coordinate systems.
    final class PaintSpace: Hashable {
        /// nil indicates that the caller could not be measured. A known
        /// zero-width or zero-height box disables objectBoundingBox paint.
        let bounds: Rect?
        let offset: Point

        init(bounds: Rect?, offset: Point) {
            self.bounds = bounds
            self.offset = offset
        }

        static func == (lhs: PaintSpace, rhs: PaintSpace) -> Bool { lhs === rhs }
        func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
    }
}

extension LayerTree.Builder {
    /// SVG 2 §13.2. Paint in a marker or use instance can come from the element that
    /// placed it. Bind currentColor here, before a descendant changes color. The
    /// receiving element still applies its own fill-opacity or stroke-opacity.
    final class PaintContext {
        let fill: DOM.Fill
        let stroke: DOM.Fill
        let fillSource: PaintContext?
        let strokeSource: PaintContext?
        private let offset: LayerTree.Point
        private var measure: (() -> LayerTree.Rect?)?
        private(set) var space: LayerTree.PaintSpace?

        init(_ state: State, offset: LayerTree.Point = .zero, bounds: @escaping () -> LayerTree.Rect?) {
            func bound(_ paint: DOM.Fill) -> DOM.Fill {
                switch paint {
                case .color(.currentColor): return .color(state.color)
                case .urlWithFallback(let url, .currentColor): return .urlWithFallback(url, state.color)
                default: return paint
                }
            }
            fill = bound(state.fill)
            stroke = bound(state.stroke)
            fillSource = state.fillSource
            strokeSource = state.strokeSource
            self.offset = offset
            measure = bounds
        }

        /// Only measure a caller if a descendant actually draws a referenced paint
        /// server. Clear the closure first so measuring text cannot re-enter it.
        /// The immutable space is the only part retained by the finished drawing.
        func capture() -> LayerTree.PaintSpace? {
            if let measure {
                self.measure = nil
                space = LayerTree.PaintSpace(bounds: measure(), offset: offset)
            }
            return space
        }
    }
}

extension LayerTree.Builder.State {
    typealias PaintContext = LayerTree.Builder.PaintContext

    /// When a context paint itself refers to an outer context, forward the original
    /// server along with its coordinates. A solid color needs no placement.
    func paint(
        _ specified: DOM.Fill?,
        inheriting value: DOM.Fill,
        from source: PaintContext?
    ) -> (DOM.Fill, PaintContext?) {
        guard let specified else { return (value, source) }
        let paint: DOM.Fill
        let origin: PaintContext?
        switch specified {
        case .contextFill:
            paint = paintContext?.fill ?? .color(.none)
            origin = paintContext?.fillSource
        case .contextStroke:
            paint = paintContext?.stroke ?? .color(.none)
            origin = paintContext?.strokeSource
        default: return (specified, nil)
        }
        if case .color = paint { return (paint, nil) }
        return (paint, origin ?? paintContext)
    }
}
