// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing
@testable import SwiftDrawDOM

struct ParserXMLGradientRecoveryTests {
    @Test(arguments: ["invalid", "", "22junk", "25% extra", "25 %", "12 px", "1e400", "1e37in"])
    func malformedCoordinatesUseTheirInitialPercentages(_ invalid: String) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="20" height="20">
                    <linearGradient id="local" x1="\(invalid)" y1="\(invalid)" x2="\(invalid)" y2="\(invalid)">
                        <stop offset="0" stop-color="green"/>
                        <stop offset="1" stop-color="blue"/>
                    </linearGradient>
                </svg>
                """
        )
        let gradient = try #require(svg.defs.linearGradients.first)
        #expect(gradient.x1 == 0)
        #expect(gradient.y1 == 0)
        #expect(gradient.x2 == 1)
        #expect(gradient.y2 == 0)
        #expect(gradient.percentageAttributes == ["x1", "y1", "x2", "y2"])
        #expect(gradient.stops.count == 2)
    }

    @Test
    func omittedAndValidCoordinatesRemainDistinct() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="20" height="20">
                    <linearGradient id="local" y1="-25%" x2=" 1px " y2=" 25% "/>
                </svg>
                """
        )
        let gradient = try #require(svg.defs.linearGradients.first)
        #expect(gradient.x1 == nil)
        #expect(gradient.y1 == -0.25)
        #expect(gradient.x2 == 1)
        #expect(gradient.y2 == 0.25)
        #expect(gradient.percentageAttributes == ["y1", "y2"])
    }

    @Test
    func malformedRadialCoordinatesUseTheirInitialPercentages() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="20" height="20">
                    <radialGradient id="local" cx="bad" cy="bad" r="1e37in" fx="invalid" fy="invalid" fr="20px!"/>
                </svg>
                """
        )
        let gradient = try #require(svg.defs.radialGradients.first)
        #expect(gradient.cx == 0.5)
        #expect(gradient.cy == 0.5)
        #expect(gradient.r == 0.5)
        #expect(gradient.fx == 0.5)
        #expect(gradient.fy == 0.5)
        #expect(gradient.fr == 0)
        #expect(gradient.percentageAttributes == ["cx", "cy", "r", "fx", "fy", "fr"])
    }

    @Test
    func strictParsingReportsTheCoordinate() {
        let element = XML.Element(name: "linearGradient", attributes: ["id": "local", "x2": "invalid"])
        #expect {
            try XMLParser().parseLinearGradient(element)
        } throws: { error in
            guard case let XMLParser.Error.invalidAttribute(name, value) = error else { return false }
            return name == "x2" && value as? String == "invalid"
        }
    }

    @Test
    func strictParsingRejectsNegativeEndRadius() {
        let element = XML.Element(name: "radialGradient", attributes: ["id": "local", "r": "-30%"])
        #expect {
            try XMLParser().parseRadialGradient(element)
        } throws: { error in
            guard case let XMLParser.Error.invalidAttribute(name, _) = error else { return false }
            return name == "r"
        }
    }
}
