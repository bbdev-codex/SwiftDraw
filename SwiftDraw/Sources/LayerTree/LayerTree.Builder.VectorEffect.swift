// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

/// `vector-effect: non-scaling-stroke` (SVG 2 §8.13): the width and the dashes of a stroke are lengths of the
/// viewport the document is drawn in, whatever transforms and viewBoxes lie in between.
///
/// Only the finished tree knows every transform above a shape, so the strokes are adjusted there. Renderers need
/// no support for them. The tile of a pattern counts as a viewport of its own.
extension LayerTree.Builder {

    static func applyFixedStrokes(in root: LayerTree.Layer) {
        // A marker can be placed several times. Its first placement decides.
        var visited = Set<ObjectIdentifier>()
        var pending = [(layer: root, parent: LayerTree.Transform.Matrix.identity)]
        while let (layer, parent) = pending.popLast() {
            guard visited.insert(ObjectIdentifier(layer)).inserted,
                SVGResourceBudget.spend(1 + layer.contents.count)
            else { continue }
            let space = layer.transform.toMatrix().concatenated(parent)
            if let mask = layer.mask { pending.append((mask, space)) }
            var isChanged = false
            let contents = layer.contents.flatMap { item -> [LayerTree.Layer.Contents] in
                switch item {
                case .layer(let child):
                    pending.append((child, space))
                case .shape(let shape, let stroke, let fill) where stroke.isFixed:
                    isChanged = true
                    return fixedStroke(stroke, of: shape, fill: fill, in: space)
                case .shape, .image, .text, .glyphs:
                    break
                }
                return [item]
            }
            if isChanged { layer.contents = contents }
        }
    }

    private static func fixedStroke(
        _ stroke: LayerTree.StrokeAttributes,
        of shape: LayerTree.Shape,
        fill: LayerTree.FillAttributes,
        in space: LayerTree.Transform.Matrix
    ) -> [LayerTree.Layer.Contents] {
        var stroke = stroke
        stroke.isFixed = false
        let scale = abs(space.a * space.d - space.b * space.c).squareRoot()
        guard scale.isFinite, scale > 0, stroke.color != .color(.none), let inverse = space.inverted() else {
            return [.shape(shape, stroke, fill)]
        }
        // a path can be longer in the viewport by at most the norm of the matrix, and has as many more dashes
        let norm = [space.a, space.b, space.c, space.d].reduce(0) { $0 + $1 * $1 }.squareRoot()
        let dashes = (Double(stroke.dashComponentCount) * Double(norm)).rounded(.up)
        guard let count = Int(exactly: dashes),
            SVGResourceBudget.consume(.pathSegments, max(0, count - stroke.dashComponentCount))
        else { return [] }
        stroke.dashComponentCount = count

        // A paint server stays in the space of its element. Turned or uniformly scaled, its stroke is exact too.
        guard case .color = stroke.color, !space.isSimilarity else {
            stroke.width /= scale
            stroke.dashArray = stroke.dashArray.map { $0 / scale }
            stroke.dashOffset /= scale
            return [.shape(shape, stroke, fill)]
        }
        guard SVGResourceBudget.consume(.layers, 1), SVGResourceBudget.spend(2 * shape.geometryWork) else { return [] }
        var strokeOnly = LayerTree.FillAttributes(color: .none, rule: fill.rule)
        strokeOnly.crispEdges = fill.crispEdges
        let viewport = LayerTree.Layer()
        viewport.transform = [.matrix(inverse)]
        viewport.contents = [.shape(.path(shape.path.applying(matrix: space)), stroke, strokeOnly)]
        let none = LayerTree.StrokeAttributes(color: .none, width: 0, cap: .butt, join: .miter, miterLimit: 4)
        return (fill.fill == .color(.none) ? [] : [.shape(shape, none, fill)]) + [.layer(viewport)]
    }
}

private extension LayerTree.Transform.Matrix {
    /// Whether it scales every direction alike
    var isSimilarity: Bool {
        let tolerance = 1e-4 * (a * a + b * b + c * c + d * d)
        return abs(a * c + b * d) <= tolerance && abs(a * a + b * b - c * c - d * d) <= tolerance
    }
}
