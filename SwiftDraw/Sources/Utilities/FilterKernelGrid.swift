// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

/// Displacement in bitmap pixels between neighbouring kernel columns (xx, xy) and
/// rows (yx, yy). Explicit kernelUnitLength follows the element's full transform.
struct FilterKernelGrid {
    let xx: Double
    let xy: Double
    let yx: Double
    let yy: Double

    init(units: SIMD2<Float>, transform: LayerTree.Transform.Matrix) {
        self.xx = Double(units.x) * Double(transform.a)
        self.xy = Double(units.x) * Double(transform.b)
        self.yx = Double(units.y) * Double(transform.c)
        self.yy = Double(units.y) * Double(transform.d)
    }

    init(pixelScale: Float = 1, flipX: Bool = false, flipY: Bool = false) {
        self.xx = Double(flipX ? -pixelScale : pixelScale)
        self.xy = 0
        self.yx = 0
        self.yy = Double(flipY ? -pixelScale : pixelScale)
    }

    // A fractional position samples both adjacent pixels along each fractional axis.
    var samplesPerTap: Int {
        let columns = xx == xx.rounded() && yx == yx.rounded() ? 1 : 2
        let rows = xy == xy.rounded() && yy == yy.rounded() ? 1 : 2
        return columns * rows
    }
}

extension LayerTree.FilterLayer.ConvolveMatrix {
    func grid(transform: LayerTree.Transform.Matrix, pixelScale: Float) -> FilterKernelGrid {
        if let kernelUnitLength {
            return FilterKernelGrid(units: kernelUnitLength, transform: transform)
        }
        // The default distance is one pixel of the filter surface. Preserve that
        // distance through the renderer's antialiasing oversample on vector contexts.
        return FilterKernelGrid(pixelScale: max(1, pixelScale), flipX: transform.a < 0, flipY: transform.d < 0)
    }
}
