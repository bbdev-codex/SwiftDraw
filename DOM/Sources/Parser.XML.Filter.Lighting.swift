// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

extension XMLParser {
    func parseLightingColor(_ attributes: any AttributeParser) -> DOM.Color {
        let color = (try? attributes.parseColor("lighting-color")) ?? .keyword(.white)
        return color == .none ? .keyword(.white) : color
    }

    func parseLighting(_ element: XML.Element) throws -> DOM.Filter.Lighting {
        let attributes: any AttributeParser = try parseAttributes(element)
        let specular = element.name == "feSpecularLighting"
        let constant = parseFiniteFloat(attributes, specular ? "specularConstant" : "diffuseConstant") ?? 1
        let exponent = parseFiniteFloat(attributes, "specularExponent") ?? 1
        // Titles, descriptions and unknown children do not obscure the first actual light.
        let light = element.children.first {
            $0.name == "feDistantLight" || $0.name == "fePointLight" || $0.name == "feSpotLight"
        }
        return DOM.Filter.Lighting(
            source: try light.map(parseLight),
            color: parseLightingColor(attributes),
            surfaceScale: parseFiniteFloat(attributes, "surfaceScale") ?? 1,
            constant: max(0, constant),
            // Filter Effects 1 §9.19 accepts a number. Modern renderers preserve
            // highlights authored outside the historical SVG 1.1 range of 1...128.
            specularExponent: specular ? max(0, exponent) : nil,
            kernelUnitLength: parseKernelUnitLength(attributes)
        )
    }

    private func parseLight(_ element: XML.Element) throws -> DOM.Filter.Light {
        let attributes: any AttributeParser = try parseAttributes(element)
        func number(_ key: String) -> DOM.Float {
            parseFiniteFloat(attributes, key) ?? 0
        }
        if element.name == "feDistantLight" {
            return .distant(azimuth: number("azimuth"), elevation: number("elevation"))
        }
        let origin = SIMD3(number("x"), number("y"), number("z"))
        guard element.name == "feSpotLight" else { return .point(origin) }
        return .spot(
            origin: origin,
            target: SIMD3(number("pointsAtX"), number("pointsAtY"), number("pointsAtZ")),
            // Filter Effects 1 §11.4. The focus of the beam can be negative and is
            // independent of the surface's specular exponent.
            exponent: parseFiniteFloat(attributes, "specularExponent") ?? 1,
            coneAngle: parseFiniteFloat(attributes, "limitingConeAngle")
        )
    }
}
