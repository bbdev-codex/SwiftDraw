// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

@testable import SwiftDrawDOM
import Testing

struct DefinitionLengthTests {
    private func parse(_ body: String, fontSize: Int = 20) throws -> DOM.SVG {
        try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="400" height="200" font-size="\(fontSize)">
                  \(body)
                </svg>
                """
        )
    }

    @Test
    func gradientPercentagesKeepTheirLocalViewportWhileLengthsUseTheDrawing() throws {
        let svg = try parse(
            """
            <svg width="200" height="100" viewBox="0 0 80 40">
              <linearGradient id="line" gradientUnits="userSpaceOnUse"
                              x1=".25in" y1="25%" x2="10vw" y2=" 50% "/>
              <radialGradient id="spot" gradientUnits="userSpaceOnUse"
                              cx="25.4Q" cy="10vh" r="2rem" fx="-.5rem" fy="50%" fr="12.7q"/>
            </svg>
            """
        )
        let viewport = XMLParser.Viewport(width: 80, height: 40)
        let line = try #require(svg.defs.linearGradients.first)
        #expect(line.viewport == viewport)
        #expect(line.x1 == 24)
        #expect(line.y1 == 0.25)
        #expect(line.x2 == 40)
        #expect(line.y2 == 0.5)
        #expect(line.percentageAttributes == ["y1", "y2"])

        let spot = try #require(svg.defs.radialGradients.first)
        #expect(spot.viewport == viewport)
        #expect(spot.cx == 24)
        #expect(spot.cy == 20)
        #expect(spot.r == 40)
        #expect(spot.fx == -10)
        #expect(spot.fy == 0.5)
        #expect(spot.fr == 12)
        #expect(spot.percentageAttributes == ["fy"])
    }

    @Test
    func patternAndFilterEdgesKeepOnlyPercentagesAsFractions() throws {
        let edges = #"x=".25px" y=" 25% " width=" 10vw " height="25.4Q""#
        let svg = try parse(
            """
            <svg width="200" height="100" viewBox="0 0 80 40">
              <pattern id="dots" patternUnits="userSpaceOnUse" \(edges)/>
              <filter id="blur" filterUnits="userSpaceOnUse" \(edges)/>
            </svg>
            """
        )
        // The first two numbers coincide. Only y should be scaled when the units are resolved.
        let viewport = XMLParser.Viewport(width: 80, height: 40)
        let pattern = try #require(svg.defs.patterns.first)
        #expect(pattern.viewport == viewport)
        #expect(pattern.x == 0.25)
        #expect(pattern.y == 0.25)
        #expect(pattern.width == 40)
        #expect(pattern.height == 24)
        #expect(pattern.percentageAttributes == ["y"])

        let filter = try #require(svg.defs.filters.first)
        #expect(filter.viewport == viewport)
        #expect(filter.x == 0.25)
        #expect(filter.y == 0.25)
        #expect(filter.width == 40)
        #expect(filter.height == 24)
        #expect(filter.percentageAttributes == ["y"])
    }

    @Test
    func definitionsAndTheirChildrenUseTheCascadedFontAtTheirOwnLocation() throws {
        let svg = try parse(
            """
            <style>.local { font-size: 75% !important }</style>
            <g font-size="32">
              <defs font-size="125%">
                <linearGradient id="line" gradientUnits="userSpaceOnUse" class="local"
                                style="font-size:12px" x1="1em" x2="1rem"/>
                <radialGradient id="spot" gradientUnits="userSpaceOnUse" r="2ch"/>
                <pattern id="dots" patternUnits="userSpaceOnUse" class="local" width=".5em" height="1ic">
                  <rect width="1em" height="1rem"/>
                </pattern>
                <filter id="blur" filterUnits="userSpaceOnUse" class="local" width="1ic" height=".5rem"/>
              </defs>
            </g>
            <linearGradient id="after" gradientUnits="userSpaceOnUse" x1="1em"/>
            """
        )
        // The definition group inherits 32px. The defs element computes 40px, and .local computes 30px.
        let line = try #require(svg.defs.linearGradients.first { $0.id == "line" })
        #expect(line.x1 == 30)
        #expect(line.x2 == 20)
        let spot = try #require(svg.defs.radialGradients.first)
        #expect(spot.r == 40)
        let pattern = try #require(svg.defs.patterns.first)
        #expect(pattern.width == 15)
        #expect(pattern.height == 30)
        let rect = try #require(pattern.childElements.first as? DOM.Rect)
        #expect(rect.width == 30)
        #expect(rect.height == 20)
        let filter = try #require(svg.defs.filters.first)
        #expect(filter.width == 30)
        #expect(filter.height == 10)
        let after = try #require(svg.defs.linearGradients.first { $0.id == "after" })
        #expect(after.x1 == 20)
    }

    @Test(arguments: ["12 px", "12 Q", "12 vw", "12 %", "12remx", "12%%", "12%junk", "12vw!", "1e37in", "1e38rem"])
    func malformedUnitsNeverSupplyANumericPrefixOrSpuriousPercentage(_ value: String) throws {
        let svg = try parse(
            """
            <linearGradient id="line" x2="\(value)"/>
            <radialGradient id="spot" r="\(value)"/>
            <pattern id="dots" width="\(value)" height="50%"/>
            <filter id="blur" width="\(value)" height="50%"/>
            """
        )
        // A malformed gradient coordinate has an initial percentage. An unreadable tile
        // or filter edge stays unset so its own inheritance and default rules can apply.
        let line = try #require(svg.defs.linearGradients.first)
        #expect(line.x2 == 1)
        #expect(line.percentageAttributes == ["x2"])
        let spot = try #require(svg.defs.radialGradients.first)
        #expect(spot.r == 0.5)
        #expect(spot.percentageAttributes == ["r"])
        let pattern = try #require(svg.defs.patterns.first)
        #expect(pattern.width == nil)
        #expect(pattern.height == 0.5)
        #expect(pattern.percentageAttributes == ["height"])
        let filter = try #require(svg.defs.filters.first)
        #expect(filter.width == nil)
        #expect(filter.height == 0.5)
        #expect(filter.percentageAttributes == ["height"])
    }

    @Test(arguments: [
        ##"<g font-size="40"><use href="#s" width="4ch"/></g>"##,
        ##"<g font-size="80"><use href="#s" width="4ch" style="font-size:50%"/></g>"##,
        ##"<g><use href="#s" width="4ch" class="caller"/></g>"##,
        ##"<g font-size="40"><use href="#s" width="20" style="width:4ch"/></g>"##,
        ##"<g font-size="40"><use href="#s" style="width:4ch !important"/></g>"##,
        ##"<g font-size="40"><use xmlns:xlink="http://www.w3.org/1999/xlink" xlink:href="#s" style="width:2em"/></g>"##,
    ])
    func symbolViewportUsesTheFontSizeAtTheUseElement(_ caller: String) throws {
        let svg = try parse(
            """
            <style>.caller { font-size: 2.5rem }</style>
            <symbol id="s"><rect width="50%" height="5"/></symbol>
            \(caller)
            """,
            fontSize: 16
        )
        let group = try #require(svg.childElements.last as? DOM.Group)
        let use = try #require(group.childElements.first as? DOM.Use)
        #expect(use.width == 80)
        let symbol = try #require(svg.childElements.first as? DOM.Symbol)
        let rect = try #require(symbol.childElements.first as? DOM.Rect)
        #expect(rect.width == 40)
    }

    @Test(arguments: ["12 px", "12 em", "12 Q", "12 %", "12 vw", "12 rem", "12\tmm"])
    func dimensionsHaveNoInternalSeparator(_ value: String) throws {
        let parser = XMLParser()
        #expect(throws: (any Error).self) { try parser.resolveLength(value, .horizontal) }
        #expect(DOM.FontSize(value) == nil)
        #expect(XMLParser.parseDashLength(value) == nil)
    }

    @Test
    func nestedViewportUsesTheNestedSvgFontAndRestoresItsParent() throws {
        let svg = try parse(
            """
            <g font-size="150%">
              <svg font-size="50%" width="10em" height="4em">
                <linearGradient id="line" x1="1em" x2="1rem"/>
                <pattern id="dots" width="1em" height="1em"/>
              </svg>
              <marker id="arrow" markerUnits="userSpaceOnUse" markerWidth="2em" markerHeight="3em">
                <rect width="1em" height="1rem"/>
              </marker>
            </g>
            <pattern id="lines" width="1em" height="1em"/>
            """
        )
        let line = try #require(svg.defs.linearGradients.first)
        #expect(line.viewport == XMLParser.Viewport(width: 150, height: 60))
        #expect(line.x1 == 15)
        #expect(line.x2 == 20)
        let dots = try #require(svg.defs.patterns.first)
        #expect(dots.viewport == line.viewport)
        #expect(dots.width == 15)
        let marker = try #require(svg.defs.markers.first)
        #expect(marker.markerWidth == 60)
        #expect(marker.markerHeight == 90)
        let mark = try #require(marker.childElements.first as? DOM.Rect)
        #expect(mark.width == 30)
        #expect(mark.height == 20)
        #expect(svg.defs.patterns.last?.width == 20)
    }
}
