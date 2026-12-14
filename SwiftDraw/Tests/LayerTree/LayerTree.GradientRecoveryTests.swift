// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDraw
@testable import SwiftDrawDOM

struct LayerTreeGradientRecoveryTests {
    @Test(arguments: ["objectBoundingBox", "userSpaceOnUse"])
    func onlyMissingCoordinatesComeFromTheTemplate(units: String) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="240" height="80">
                    <linearGradient id="source" x1="30%" y1="50%" x2="0" y2="100%" gradientUnits="\(units)">
                        <stop offset="0" stop-color="green"/>
                        <stop offset="1" stop-color="blue"/>
                    </linearGradient>
                    <linearGradient id="middle" href="#source" x2="invalid" y1="invalid"/>
                    <linearGradient id="local" href="#middle"/>
                </svg>
                """
        )
        let local = try #require(svg.defs.linearGradients.first { $0.id == "local" })
        let gradient = try #require(LayerTree.Builder(svg: svg).makeGradient(for: local))
        let width: LayerTree.Float = units == "userSpaceOnUse" ? 240 : 1
        let height: LayerTree.Float = units == "userSpaceOnUse" ? 80 : 1
        #expect(gradient.start == LayerTree.Point(0.3 * width, 0))
        #expect(gradient.end == LayerTree.Point(width, height))
        #expect(gradient.gradient.stops.count == 2)
    }

    @Test
    func malformedRadialCoordinatesOverrideOnlyTheirOwnTemplateValues() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="240" height="80">
                    <radialGradient id="source" gradientUnits="userSpaceOnUse"
                                    cx="10" cy="25%" r="40" fx="30%" fy="12" fr="8">
                        <stop offset="0" stop-color="green"/>
                        <stop offset="1" stop-color="blue"/>
                    </radialGradient>
                    <radialGradient id="middle" href="#source" cx="bad" r="40junk" fy="bad" fr="bad"/>
                    <radialGradient id="local" href="#middle"/>
                </svg>
                """
        )
        let local = try #require(svg.defs.radialGradients.first { $0.id == "local" })
        let gradient = try #require(LayerTree.Builder(svg: svg).makeGradient(for: local))
        #expect(gradient.endCenter == LayerTree.Point(120, 20))
        #expect(gradient.endRadius == 0.5 * LayerTree.Float(32_000).squareRoot())
        #expect(gradient.center == LayerTree.Point(72, 40))
        #expect(gradient.radius == 0)
        #expect(gradient.gradient.stops.count == 2)
    }
}
