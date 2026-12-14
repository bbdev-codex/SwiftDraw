// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

/// Sobel derivatives of the alpha channel, with the one-sided edge kernels in
/// Filter Effects 1 §9.11. No height or normal image is materialized.
struct FilterHeightMap {
    let alpha: UnsafePointer<UInt8>
    let width: Int
    let height: Int

    struct Gradient {
        var x: Double
        var y: Double
    }

    // The common case samples adjacent device pixels. The gradient is converted
    // to user units by the transpose of the user-to-pixel transform at the caller.
    func gradient(x: Int, y: Int) -> Gradient {
        let stride = width * 4
        let p = alpha + y * stride + x * 4
        if x > 0 && x + 1 < width && y > 0 && y + 1 < height {
            let top = p - stride
            let bottom = p + stride
            let tl = Double(top[-4])
            let tr = Double(top[4])
            let bl = Double(bottom[-4])
            let br = Double(bottom[4])
            let dx = tr - tl + 2 * (Double(p[4]) - Double(p[-4])) + br - bl
            let dy = bl - tl + 2 * (Double(bottom[0]) - Double(top[0])) + br - tr
            return Gradient(x: dx / (4 * 255), y: dy / (4 * 255))
        }
        let left = x > 0 ? -4 : 0
        let right = x + 1 < width ? 4 : 0
        let top = y > 0 ? p - stride : p
        let bottom = y + 1 < height ? p + stride : p
        return Self.sobel(
            topLeft: Double(top[left]),
            top: Double(top[0]),
            topRight: Double(top[right]),
            left: Double(p[left]),
            right: Double(p[right]),
            bottomLeft: Double(bottom[left]),
            bottom: Double(bottom[0]),
            bottomRight: Double(bottom[right]),
            hasLeft: left != 0,
            hasRight: right != 0,
            hasTop: y > 0,
            hasBottom: y + 1 < height
        )
    }

    struct Kernel {
        var xx: Double
        var xy: Double
        var yx: Double
        var yy: Double

        init(units: SIMD2<Float>, transform: LayerTree.Transform.Matrix) {
            self.xx = Double(units.x) * Double(transform.a)
            self.xy = Double(units.x) * Double(transform.b)
            self.yx = Double(units.y) * Double(transform.c)
            self.yy = Double(units.y) * Double(transform.d)
        }
    }

    // An explicit kernelUnitLength specifies offsets along the user axes. Bilinear
    // sampling supports fractional offsets, rotation and skew with a fixed cost.
    func gradient(x: Int, y: Int, kernel k: Kernel) -> Gradient {
        let x = Double(x)
        let y = Double(y)
        func contains(_ x: Double, _ y: Double) -> Bool {
            x >= 0 && y >= 0 && x <= Double(width - 1) && y <= Double(height - 1)
        }
        let left = contains(x - k.xx, y - k.xy)
        let right = contains(x + k.xx, y + k.xy)
        let top = contains(x - k.yx, y - k.yy)
        let bottom = contains(x + k.yx, y + k.yy)
        func sample(_ dx: Double, _ dy: Double) -> Double {
            bilinear(x: x + dx * k.xx + dy * k.yx, y: y + dx * k.xy + dy * k.yy)
        }
        let l: Double = left ? -1 : 0
        let r: Double = right ? 1 : 0
        let t: Double = top ? -1 : 0
        let b: Double = bottom ? 1 : 0
        return Self.sobel(
            topLeft: sample(l, t),
            top: sample(0, t),
            topRight: sample(r, t),
            left: sample(l, 0),
            right: sample(r, 0),
            bottomLeft: sample(l, b),
            bottom: sample(0, b),
            bottomRight: sample(r, b),
            hasLeft: left,
            hasRight: right,
            hasTop: top,
            hasBottom: bottom
        )
    }

    private func bilinear(x: Double, y: Double) -> Double {
        guard x.isFinite, y.isFinite else { return 0 }
        let x = max(0, min(x, Double(width - 1)))
        let y = max(0, min(y, Double(height - 1)))
        let column = Int(x)
        let row = Int(y)
        let top = alpha + 4 * (row * width + column)
        let bottom = row + 1 < height ? top + 4 * width : top
        let next = column + 1 < width ? 4 : 0
        let dx = x - Double(column)
        let dy = y - Double(row)
        let a = Double(top[0]) * (1 - dx) + Double(top[next]) * dx
        let b = Double(bottom[0]) * (1 - dx) + Double(bottom[next]) * dx
        return a * (1 - dy) + b * dy
    }

    // An unavailable column or row contributes no smoothing weight. The derivative
    // along an edge uses one interval instead of two. A singleton axis has no slope.
    private static func sobel(
        topLeft: Double,
        top: Double,
        topRight: Double,
        left: Double,
        right: Double,
        bottomLeft: Double,
        bottom: Double,
        bottomRight: Double,
        hasLeft: Bool,
        hasRight: Bool,
        hasTop: Bool,
        hasBottom: Bool
    ) -> Gradient {
        let l: Double = hasLeft ? 1 : 0
        let r: Double = hasRight ? 1 : 0
        let t: Double = hasTop ? 1 : 0
        let b: Double = hasBottom ? 1 : 0
        let dx = t * (topRight - topLeft) + 2 * (right - left) + b * (bottomRight - bottomLeft)
        let dy = l * (bottomLeft - topLeft) + 2 * (bottom - top) + r * (bottomRight - topRight)
        return Gradient(
            x: l + r == 0 ? 0 : 2 * dx / ((l + r) * (2 + t + b) * 255),
            y: t + b == 0 ? 0 : 2 * dy / ((t + b) * (2 + l + r) * 255)
        )
    }
}
