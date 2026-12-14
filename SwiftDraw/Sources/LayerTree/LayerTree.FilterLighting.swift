// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension LayerTree.FilterLayer {
    struct Lighting: Hashable {
        var source: DOM.Filter.Light
        var color: LayerTree.Color
        var surfaceScale: Float
        var constant: Float
        var specularExponent: Float?
        var kernelUnitLength: SIMD2<Float>?

        init?(
            _ model: DOM.Filter.Lighting,
            color: LayerTree.Color,
            origin: LayerTree.Point,
            scale: LayerTree.Size
        ) {
            guard let source = model.source else { return nil }
            // X and Y use their own dimensions. Z coordinates use the normalized diagonal.
            let diagonal = hypot(Double(scale.width), Double(scale.height)) / Double(2).squareRoot()
            func finite(_ value: Double) -> Float {
                let maximum = Double(Float.greatestFiniteMagnitude)
                return Float(max(-maximum, min(value, maximum)))
            }
            func position(_ vector: SIMD3<Float>) -> SIMD3<Float> {
                SIMD3(
                    finite(Double(origin.x) + Double(vector.x) * Double(scale.width)),
                    finite(Double(origin.y) + Double(vector.y) * Double(scale.height)),
                    finite(Double(vector.z) * diagonal)
                )
            }

            switch source {
            case .distant:
                self.source = source
            case .point(let point):
                self.source = .point(position(point))
            case .spot(let light, let target, let exponent, let angle):
                self.source = .spot(
                    origin: position(light),
                    target: position(target),
                    exponent: exponent,
                    coneAngle: angle
                )
            }
            self.color = color
            // surfaceScale is the numeric height multiplier, independent of the
            // coordinate units of the light source and kernel lengths.
            self.surfaceScale = model.surfaceScale
            self.constant = model.constant
            self.specularExponent = model.specularExponent
            self.kernelUnitLength = model.kernelUnitLength.flatMap { unit in
                let x = finite(Double(unit.x) * Double(scale.width))
                let y = finite(Double(unit.y) * Double(scale.height))
                return x > 0 && y > 0 ? SIMD2(x, y) : nil
            }
        }
    }
}
