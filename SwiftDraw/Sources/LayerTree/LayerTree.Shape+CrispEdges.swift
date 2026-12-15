// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension LayerTree.Shape {
    /// SVG 2 §13.10.1 permits snapping only horizontal and vertical edges.
    /// With antialiasing off Quartz includes every pixel touched by a fill.
    /// This closes grid seams but can inflate a small circle or break a thin diagonal.
    func followsGrid(filled: Bool) -> Bool {
        guard SVGResourceBudget.spend(geometryWork) else { return false }
        switch self {
        case .ellipse:
            return false
        case .rect(_, let radii):
            return radii.width == 0 || radii.height == 0
        case .line(let points):
            return Self.followsGrid(points, closed: filled)
        case .polygon(let points):
            return Self.followsGrid(points, closed: true)
        case .path(let path):
            var origin = LayerTree.Point.zero
            var current = origin
            for segment in path.segments {
                switch segment {
                case .move(let point):
                    if filled && !current.aligned(with: origin) { return false }
                    origin = point
                    current = point
                case .line(let point):
                    guard current.aligned(with: point) else { return false }
                    current = point
                case .close:
                    guard current.aligned(with: origin) else { return false }
                    current = origin
                case .cubic:
                    return false
                }
            }
            // Fill closes open subpaths even when the author omitted the final Z.
            return !filled || current.aligned(with: origin)
        }
    }

    private static func followsGrid(_ points: [LayerTree.Point], closed: Bool) -> Bool {
        guard let first = points.first else { return false }
        var current = first
        for point in points.dropFirst() {
            guard current.aligned(with: point) else { return false }
            current = point
        }
        return !closed || current.aligned(with: first)
    }
}

private extension LayerTree.Point {
    func aligned(with other: Self) -> Bool {
        x == other.x || y == other.y
    }
}

extension LayerTree.Transform {
    var preservesGrid: Bool {
        switch self {
        case .scale, .translate: return true
        case .matrix(let m):
            return (m.b == 0 && m.c == 0) || (m.a == 0 && m.d == 0)
        case .rotate(let angle):
            // Allow rounding when converting an authored quarter-turn from degrees.
            return abs(angle.remainder(dividingBy: .pi / 2)) < 0.000001
        }
    }
}
