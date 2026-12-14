// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing
@testable import SwiftDrawDOM

struct ParserXMLFilterLightingTests {
    private func parse(_ primitive: String) throws -> DOM.Filter.Primitive {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="16" height="16" xmlns="http://www.w3.org/2000/svg">
                  <filter id="f" lighting-color="red" color="green">
                    \(primitive)
                  </filter>
                </svg>
                """
        )
        return try #require(svg.defs.filters.first?.primitives.first)
    }

    @Test
    func firstLightAmongDescriptiveAndUnknownChildren() throws {
        let primitive = try parse(
            """
            <feDiffuseLighting in="SourceAlpha" result="bump" surfaceScale="-5" kernelUnitLength="2">
              <title>Fixture</title>
              <desc>Use only the distant light</desc>
              <unknown/>
              <feDistantLight azimuth="-30" elevation="45"/>
              <fePointLight x="1" y="2" z="9"/>
            </feDiffuseLighting>
            """
        )
        let model = DOM.Filter.Lighting(
            source: .distant(azimuth: -30, elevation: 45),
            color: .keyword(.white),
            surfaceScale: -5,
            constant: 1,
            specularExponent: nil,
            kernelUnitLength: SIMD2(2, 2)
        )
        #expect(primitive.effect == .lighting(model))
        #expect(primitive.inputs == [.sourceAlpha])
        #expect(primitive.result == "bump")
    }

    @Test
    func spotFocusAndHighlightExponentsAreIndependent() throws {
        let primitive = try parse(
            """
            <feSpecularLighting style="lighting-color:currentColor" kernelUnitLength=".5,2"
                                specularExponent="64" specularConstant=".25">
              <feSpotLight x="1" y="2" z="3" pointsAtX="-5" pointsAtY="2"
                           specularExponent=".75" limitingConeAngle="30"/>
            </feSpecularLighting>
            """
        )
        let model = DOM.Filter.Lighting(
            source: .spot(origin: SIMD3(1, 2, 3), target: SIMD3(-5, 2, 0), exponent: 0.75, coneAngle: 30),
            color: .keyword(.green),
            surfaceScale: 1,
            constant: 0.25,
            specularExponent: 64,
            kernelUnitLength: SIMD2(0.5, 2)
        )
        #expect(primitive.effect == .lighting(model))
    }

    @Test(arguments: [0, 256])
    func preservesAuthoredHighlightSharpness(_ exponent: Int) throws {
        let primitive = try parse(
            """
            <feSpecularLighting specularExponent="\(exponent)">
              <feDistantLight/>
            </feSpecularLighting>
            """
        )
        guard case .lighting(let lighting) = primitive.effect else {
            Issue.record("Expected specular lighting")
            return
        }
        #expect(lighting.specularExponent == DOM.Float(exponent))
    }

    @Test(
        arguments: [
            ("-10", -10), ("-.125", -0.125), ("0", 0), ("256", 256),
            ("-Infinity", 1), ("NaN", 1), ("-1e200", 1),
        ] as [(String, DOM.Float)]
    )
    func preservesFiniteSpotFocusIndependentlyOfHighlightSharpness(value: String, expected: DOM.Float) throws {
        let primitive = try parse(
            """
            <feSpecularLighting specularExponent="8">
              <feSpotLight z="10" specularExponent="\(value)"/>
            </feSpecularLighting>
            """
        )
        guard case .lighting(let lighting) = primitive.effect else {
            Issue.record("Expected specular lighting")
            return
        }
        #expect(lighting.specularExponent == 8)
        #expect(lighting.source == .spot(origin: SIMD3(0, 0, 10), target: .zero, exponent: expected, coneAngle: nil))
    }

    @Test(arguments: ["0", "-1 2", "1 2 3", "NaN", "5e99"])
    func invalidKernelUsesNativeSpacing(_ value: String) throws {
        let primitive = try parse(
            """
            <feDiffuseLighting lighting-color="inherit" surfaceScale="NaN" diffuseConstant="-5"
                               kernelUnitLength="\(value)">
              <fePointLight z="Infinity"/>
            </feDiffuseLighting>
            """
        )
        let model = DOM.Filter.Lighting(
            source: .point(.zero),
            color: .keyword(.red),
            surfaceScale: 1,
            constant: 0,
            specularExponent: nil,
            kernelUnitLength: nil
        )
        #expect(primitive.effect == .lighting(model))
    }
}
