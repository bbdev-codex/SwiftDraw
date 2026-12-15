// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

extension LayerTree.CommandGenerator {
    /// Context paints must be continuous between a connector and its markers, or
    /// between siblings in one use. Leave paths, clipping and all compositing in
    /// place. Move just the paint server into the coordinates of this shape.
    static func place(
        _ paint: LayerTree.FillAttributes.Fill,
        from space: LayerTree.PaintSpace,
        through layers: [LayerTree.Layer]
    ) -> LayerTree.FillAttributes.Fill {
        if case .color = paint { return paint }
        guard let placement = space.placement(in: layers) else { return .none }

        func gradientTransform(
            units: LayerTree.Gradient.Units,
            transform: [LayerTree.Transform]
        ) -> [LayerTree.Transform]? {
            guard SVGResourceBudget.spend(transform.count + 3),
                let original = makeGradientTransforms(units: units, transform: transform, in: space.bounds ?? .zero)
            else { return nil }
            // Keep the transform order used by the gradient renderer, including
            // the object box. The spread calculation needs the same placement.
            let placed = [.matrix(placement)] + original
            return placed.toMatrix().hasFiniteInverse ? placed : nil
        }

        switch paint {
        case .color: return paint
        case .linearGradient(var gradient):
            // A measurement limit should leave a visible gradient on the receiving
            // shape. User-space servers still use their exact instance transform.
            if gradient.units == .objectBoundingBox, space.bounds == nil { return paint }
            guard let placed = gradientTransform(units: gradient.units, transform: gradient.transform) else {
                return .none
            }
            gradient.transform = placed
            gradient.units = .userSpaceOnUse
            return .linearGradient(gradient)
        case .radialGradient(var gradient):
            if gradient.units == .objectBoundingBox, space.bounds == nil { return paint }
            guard let placed = gradientTransform(units: gradient.units, transform: gradient.transform) else {
                return .none
            }
            gradient.transform = placed
            gradient.units = .userSpaceOnUse
            return .radialGradient(gradient)
        case .pattern(let pattern):
            if pattern.needsBounds, space.bounds == nil { return paint }
            // The tile and its contents stay in the original paint server space.
            // Only the matrix mapping them to the current shape changes. Never
            // mutate the template shared by other vertices.
            let transform = pattern.transform.concatenated(placement)
            guard transform.hasFiniteInverse else { return .none }
            let placed = LayerTree.Pattern(
                frame: pattern.frame,
                contentUnits: pattern.contentUnits,
                units: pattern.units
            )
            placed.viewBox = pattern.viewBox
            placed.preserveAspectRatio = pattern.preserveAspectRatio
            placed.contents = pattern.contents
            placed.transform = transform
            return .pattern(placed)
        }
    }
}

private extension LayerTree.PaintSpace {
    /// Compose only the transform chain inside this particular instance.
    /// A nested context may be forwarding a still earlier caller's paint.
    func placement(in layers: [LayerTree.Layer]) -> LayerTree.Transform.Matrix? {
        var matrix = LayerTree.Transform.Matrix.identity
        for layer in layers.reversed() {
            guard SVGResourceBudget.spend(1 + layer.transform.count) else { return nil }
            matrix = matrix.concatenated(layer.transform.toMatrix())
            if layer.paintSpace === self {
                // The use element's x/y are part of its own user space (§5.5.2).
                matrix.tx -= offset.x
                matrix.ty -= offset.y
                guard let inverse = matrix.inverted(), inverse.isFinite else { return nil }
                return inverse
            }
        }
        return nil
    }
}

private extension LayerTree.Transform.Matrix {
    var isFinite: Bool {
        a.isFinite && b.isFinite && c.isFinite && d.isFinite && tx.isFinite && ty.isFinite
    }

    var hasFiniteInverse: Bool {
        isFinite && inverted()?.isFinite == true
    }
}
