// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM

extension CGMutablePath {
    /// Core Graphics can produce very long spikes or gaps while stroking a cubic whose
    /// endpoint control arm is tiny relative to its chord. Subdivide only those ends with
    /// de Casteljau's algorithm. The curve, endpoint tangents and authored markers stay intact.
    func addSVGCubic(to end: CGPoint, control1: CGPoint, control2: CGPoint) -> Bool {
        let start = currentPoint
        func distanceSquared(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let x = a.x - b.x
            let y = a.y - b.y
            return x * x + y * y
        }

        // Use a dimensionless threshold so the choice is stable under uniform scaling.
        // A coincident control is an ordinary degenerate tangent Core Graphics handles.
        let interval: CGFloat = 1 / 512
        let threshold = distanceSquared(start, end) * interval * interval
        let first = distanceSquared(start, control1)
        let last = distanceSquared(control2, end)
        let splitFirst = first > 0 && first < threshold
        let splitLast = last > 0 && last < threshold
        let extra = (splitFirst ? 1 : 0) + (splitLast ? 1 : 0)
        guard extra > 0 else {
            addCurve(to: end, control1: control1, control2: control2)
            return true
        }
        guard SVGResourceBudget.consume(.pathSegments, extra) else { return false }

        var remainder = Cubic(a: start, b: control1, c: control2, d: end)
        // Isolate a short interval of the parameter domain at either affected endpoint.
        if splitFirst {
            remainder = remainder.appendPrefix(to: self, through: interval)
        }
        if splitLast {
            remainder = remainder.appendPrefix(to: self, through: 1 - interval)
        }
        addCurve(to: remainder.d, control1: remainder.b, control2: remainder.c)
        return true
    }
}

private struct Cubic {
    var a: CGPoint
    var b: CGPoint
    var c: CGPoint
    var d: CGPoint

    func appendPrefix(to path: CGMutablePath, through t: CGFloat) -> Self {
        func interpolate(_ p: CGPoint, _ q: CGPoint) -> CGPoint {
            CGPoint(x: p.x + t * (q.x - p.x), y: p.y + t * (q.y - p.y))
        }
        let ab = interpolate(a, b)
        let bc = interpolate(b, c)
        let cd = interpolate(c, d)
        let abc = interpolate(ab, bc)
        let bcd = interpolate(bc, cd)
        let split = interpolate(abc, bcd)
        path.addCurve(to: split, control1: ab, control2: abc)
        return Cubic(a: split, b: bcd, c: cd, d: d)
    }
}
#endif
