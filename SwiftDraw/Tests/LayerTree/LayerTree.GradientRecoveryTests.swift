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

    @Test(arguments: ["-1", "-20%", "-2px"])
    func negativeRadiusInvalidatesOnlyTheResolvedServer(_ radius: String) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="100" height="100">
                    <radialGradient id="source" r="\(radius)">
                        <stop offset="0" stop-color="green"/>
                        <stop offset="1" stop-color="blue"/>
                    </radialGradient>
                    <radialGradient id="alias" href="#source"/>
                    <radialGradient id="corrected" href="#source" r="25%"/>
                    <linearGradient id="linear" href="#source"/>
                </svg>
                """
        )
        let builder = LayerTree.Builder(svg: svg)
        let source = try #require(DOM.URL(string: "#source"))
        let alias = try #require(DOM.URL(string: "#alias"))
        var state = LayerTree.Builder.State()
        state.fill = .url(source)
        state.stroke = .url(alias)
        state.strokeWidth = 2
        #expect(builder.makeFillAttributes(with: state).fill == .color(.none))
        #expect(builder.makeStrokeAttributes(with: state).color == .color(.none))
        state.fill = .urlWithFallback(alias, .keyword(.red))
        state.stroke = .urlWithFallback(source, .keyword(.blue))
        #expect(builder.makeFillAttributes(with: state).fill == .color(LayerTree.Color(255, 0, 0)))
        #expect(builder.makeStrokeAttributes(with: state).color == .color(LayerTree.Color(0, 0, 255)))

        let invalid = try #require(svg.defs.radialGradients.first)
        #expect(builder.makeGradient(for: invalid) == nil)
        let corrected = try #require(svg.defs.radialGradients.last)
        let radial = try #require(builder.makeGradient(for: corrected))
        #expect(radial.endRadius == 0.25)
        #expect(radial.gradient.stops.count == 2)
        let otherKind = try #require(svg.defs.linearGradients.first)
        let linear = try #require(builder.makeGradient(for: otherKind))
        #expect(linear.gradient.stops == radial.gradient.stops)
    }

    @Test
    func invalidSingleStopUsesFallbackAndZeroRadiusRemainsValid() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="100" height="100">
                    <radialGradient id="negative" r="-1"><stop stop-color="green"/></radialGradient>
                    <radialGradient id="zero" href="#negative" r="0"/>
                </svg>
                """
        )
        let builder = LayerTree.Builder(svg: svg)
        var state = LayerTree.Builder.State()
        let negative = try #require(DOM.URL(string: "#negative"))
        state.fill = .urlWithFallback(negative, .keyword(.red))
        #expect(builder.makeFillAttributes(with: state).fill == .color(LayerTree.Color(255, 0, 0)))
        let zero = try #require(DOM.URL(string: "#zero"))
        state.fill = .urlWithFallback(zero, .keyword(.red))
        #expect(builder.makeFillAttributes(with: state).fill == .color(LayerTree.Color(0, 128, 0)))
    }

    @Test
    func nonfiniteRadiusAfterViewportResolutionUsesFallback() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="600" height="600">
                    <radialGradient id="large" gradientUnits="userSpaceOnUse" r="1e38%">
                        <stop stop-color="green"/>
                    </radialGradient>
                </svg>
                """
        )
        let builder = LayerTree.Builder(svg: svg)
        let large = try #require(DOM.URL(string: "#large"))
        var state = LayerTree.Builder.State()
        state.fill = .urlWithFallback(large, .keyword(.red))
        #expect(builder.makeFillAttributes(with: state).fill == .color(LayerTree.Color(255, 0, 0)))
    }

    @Test
    func negativeFocalRadiusKeepsTheGradientAndZeroEndRadiusIsValid() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="100" height="100">
                    <radialGradient id="zero" fr="-20%" r="0">
                        <stop stop-color="green"/>
                        <stop offset="1" stop-color="blue"/>
                    </radialGradient>
                </svg>
                """
        )
        let local = try #require(svg.defs.radialGradients.first)
        let gradient = try #require(LayerTree.Builder(svg: svg).makeGradient(for: local))
        #expect(gradient.radius == 0)
        #expect(gradient.endRadius == 0)
    }

    /// SVG 1.1 §13.2.4: painting "is to occur as if 'none' were specified"
    @Test(arguments: ["linearGradient", "radialGradient"])
    func gradientsWithoutStopsPaintNothing(_ name: String) throws {
        let svg = try DOM.SVG.parse(xml: #"<svg width="9" height="9"><\#(name) id="a"/></svg>"#)
        let builder = LayerTree.Builder(svg: svg)
        let url = try #require(DOM.URL(string: "#a"))
        var state = LayerTree.Builder.State()
        state.fill = .url(url)
        #expect(builder.makeFillAttributes(with: state).fill == .color(.none))
        state.fill = .urlWithFallback(url, .keyword(.red))
        #expect(builder.makeFillAttributes(with: state).fill == .color(.none))
    }

    /// SVG 1.1 §13.2.2 and §13.2.3
    @Test(arguments: [
        #"<linearGradient id="a" x2="0">"#,
        #"<linearGradient id="a" gradientUnits="userSpaceOnUse" x1="5" y1="50%" x2="5" y2="5" >"#,
    ])
    func gradientsWithoutLengthPaintTheLastStop(_ element: String) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="10" height="10">
                    \(element)<stop stop-color="red"/><stop offset="1" stop-color="blue" stop-opacity=".5"/></linearGradient>
                </svg>
                """
        )
        var state = LayerTree.Builder.State()
        state.fill = .url(try #require(DOM.URL(string: "#a")))
        let blue = LayerTree.Color(0, 0, 255).withMultiplyingAlpha(0.5)
        #expect(LayerTree.Builder(svg: svg).makeFillAttributes(with: state).fill == .color(blue))
    }
}
