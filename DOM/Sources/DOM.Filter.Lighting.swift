// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

package extension DOM.Filter {
    // Filter Effects 1 §§9.11, 9.19 and 11. Coordinates are in primitiveUnits, angles in degrees.
    enum Light: Hashable {
        case distant(azimuth: DOM.Float, elevation: DOM.Float)
        case point(SIMD3<DOM.Float>)
        case spot(
            origin: SIMD3<DOM.Float>,
            target: SIMD3<DOM.Float>,
            exponent: DOM.Float,
            coneAngle: DOM.Float?
        )
    }

    struct Lighting: Hashable {
        package var source: Light?
        package var color: DOM.Color
        package var surfaceScale: DOM.Float
        package var constant: DOM.Float
        // A missing exponent identifies diffuse lighting.
        package var specularExponent: DOM.Float?
        package var kernelUnitLength: SIMD2<DOM.Float>?
    }
}
