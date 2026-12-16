// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDrawDOM
import Testing

struct DocumentLengthTests {
    private func parse(
        _ body: String,
        attributes: String = #"width="400" height="200""#,
        viewport: SwiftDrawDOM.XMLParser.Viewport? = nil
    ) throws -> DOM.SVG {
        let xml = #"<svg xmlns="http://www.w3.org/2000/svg" \#(attributes)>\#(body)</svg>"#
        return try DOM.SVG.parse(data: Data(xml.utf8), defaultViewport: viewport)
    }

    private final class Measurements: SVGFontMeasurements {
        func measure(_ property: DOM.FontMeasurement, for metrics: DOM.FontMetrics) -> DOM.Float? {
            let size = metrics.size
            switch property {
            case .xHeight: return size * 3 / 8
            case .capHeight: return size * 5 / 8
            case .lineHeight: return size * 7 / 4
            case .advance(let character, let vertical):
                if character == "0" { return size * (vertical ? 9 : 5) / 8 }
                return size * (vertical ? 10 : 7) / 8
            }
        }
    }

    @Test
    func measuredGeometryKeepsRootLocalAndInheritedStylesSeparate() throws {
        let svg = try DOM.DocumentLengths.$makeFonts.withValue({ _ in Measurements() }) {
            try parse(
                """
                <rect width="2ex" height="1cap" x="1rex" y="1rcap" font-size="32"/>
                <rect x="1rch" y="1ric" width="1ch" height="1ic" font-size="32" writing-mode="horizontal-tb"/>
                <rect x="1lh" y="1rlh" font-size="2cap" style="line-height:1ex" width="1em" height="1cap"/>
                """,
                attributes: """
                    width="10ex" height="6rcap" font-size="16" style="font-family: serif; writing-mode: vertical-rl"
                    text-orientation="upright"
                    """
            )
        }
        #expect(svg.width == 60)
        #expect(svg.height == 60)
        let rects = svg.childElements.compactMap { $0 as? DOM.Rect }
        #expect(rects.map(\.x) == [6, 18, 7.5])
        #expect(rects.map(\.y) == [10, 20, 28])
        #expect(rects.map(\.width) == [24, 20, 20])
        #expect(rects.map(\.height) == [20, 28, 12.5])
    }

    @Test(arguments: ["0cap", "0rcap", "3CAP", "3rCaP"])
    func capHeightRequiresAMeasurementBackend(_ unit: String) throws {
        let svg = try parse(#"<rect width="\#(unit)" height="5"/>"#)
        #expect(svg.childElements.isEmpty)
    }

    @Test
    func filtersMeasureTheLocalXAndRootCapAtUseTime() {
        var root = DOM.PresentationAttributes()
        root.fontSize = 16
        root.fontFamily = [.keyword(.serif)]
        let document = DOM.DocumentLengths(root: root, viewport: nil, fonts: Measurements())
        let horizontal = DOM.UnitLength(2, unit: .ex)
        let vertical = DOM.UnitLength(-3, documentUnit: .rcap)
        let small = document.root
        var large = small
        large.size = 32
        #expect(horizontal.resolve(in: document, font: small) == 12)
        #expect(horizontal.resolve(in: document, font: large) == 24)
        #expect(vertical.resolve(in: document, font: small) == -30)
        #expect(vertical.resolve(in: document, font: large) == -30)
        #expect(horizontal.resolve(fontSize: 16) == 16)
    }

    @Test(arguments: ["vertical-lr", "vertical-rl", "tb-rl"])
    func uprightZeroUsesItsHeightAsTheCharacterAdvance(_ mode: String) throws {
        let svg = try parse(
            """
            <style>.rotate { text-orientation: sideways !important }</style>
            <rect font-size="12" width="2ch" height="2rch"/>
            <rect class="rotate" style="text-orientation:upright" width="2ch" height="2rch"/>
            <rect writing-mode="horizontal-tb" width="2ch" height="2rch"/>
            <rect glyph-orientation-vertical="90" width="2ch" height="2rch"/>
            <rect style="line-height:2ch" width="1lh" height="1rlh"/>
            <defs style="writing-mode:horizontal-tb">
              <linearGradient id="g" gradientUnits="userSpaceOnUse" x1="2ch" x2="2rch"/>
            </defs>
            """,
            attributes: """
                width="200" height="80" font-size="16" style="writing-mode:\(mode);text-orientation:upright;line-height:2rch"
                """
        )
        let rects = svg.childElements.compactMap { $0 as? DOM.Rect }
        #expect(rects.map(\.width) == [24, 16, 16, 16, 32])
        #expect(rects.map(\.height) == [32, 32, 32, 32, 32])
        let gradient = try #require(svg.defs.linearGradients.first)
        #expect(gradient.x1 == 16)
        #expect(gradient.x2 == 32)
    }

    @Test(arguments: ["Q", "q"])
    func quarterMillimetersAreAbsolute(_ unit: String) throws {
        let svg = try parse(
            #"<rect x="-12.7\#(unit)" width="127\#(unit)" height="25.4\#(unit)" stroke-width="6.35\#(unit)"/>"#,
            attributes: #"width="254\#(unit)" height="127\#(unit)" font-size="25.4\#(unit)""#
        )
        #expect(svg.width == 240)
        #expect(svg.height == 120)
        #expect(svg.attributes.fontSize == .length(24))
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.x == -12)
        #expect(rect.width == 120)
        #expect(rect.height == 24)
        #expect(rect.attributes.strokeWidth == .absolute(6))
        let filter = try SwiftDrawDOM.XMLParser.parseFilterValue("blur(12.7\(unit))")
        guard case let .function(.blur(length)) = filter.first else {
            Issue.record("Missing blur radius")
            return
        }
        #expect(length.resolve(fontSize: 80) == 12)
    }

    @Test
    func localAndRootTypeUnitsRespectTheCascade() throws {
        let svg = try parse(
            """
            <style>svg { font-size: 20px !important }</style>
            <rect font-size="32" x="1rem" y="2ch" width="3ic" height="4em"/>
            <rect font-size="64" x="2rex" y="1rch" width="4ric" height="1ex"/>
            """,
            attributes: #"width="18rem" height="10em" style="font-size: 42px""#
        )
        #expect(svg.width == 360)
        #expect(svg.height == 200)
        try #require(svg.childElements.count == 2)
        let a = try #require(svg.childElements[0] as? DOM.Rect)
        let b = try #require(svg.childElements[1] as? DOM.Rect)
        #expect(a.x == 20)
        #expect(a.y == 32)
        #expect(a.width == 96)
        #expect(a.height == 128)
        #expect(b.x == 20)
        #expect(b.y == 10)
        #expect(b.width == 80)
        #expect(b.height == 32)
    }

    @Test
    func viewportUsesTheOuterSizeWhilePercentUsesTheNearestViewBox() throws {
        let svg = try parse(
            """
            <rect x="10vw" y="20vh" width="25vmax" height="25vmin"/>
            <svg width="40%" height="50%" viewBox="0 0 60 30">
              <rect x="10%" y="10%" width="5vW" height="5VH"/>
            </svg>
            """,
            attributes: #"width="800" height="400" viewBox="0 0 400 200""#
        )
        try #require(svg.childElements.count == 2)
        let outer = try #require(svg.childElements.first as? DOM.Rect)
        #expect(outer.x == 80)
        #expect(outer.y == 80)
        #expect(outer.width == 200)
        #expect(outer.height == 100)
        let nested = try #require(svg.childElements.last as? DOM.SVG)
        #expect(nested.width == 160)
        #expect(nested.height == 100)
        let inner = try #require(nested.childElements.first as? DOM.Rect)
        #expect(inner.x == 6)
        #expect(inner.y == 3)
        #expect(inner.width == 40)
        #expect(inner.height == 20)
    }

    @Test(arguments: ["vertical-lr", "vertical-rl", "tb-rl"])
    func logicalAxesFollowTheRootNotTheChild(_ mode: String) throws {
        let svg = try parse(
            #"<rect writing-mode="horizontal-tb" width="20vi" height="25vb"/>"#,
            attributes: #"width="80vw" height="20vh" style="writing-mode:\#(mode)""#,
            viewport: .init(width: 500, height: 300)
        )
        #expect(svg.width == 400)
        #expect(svg.height == 60)
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.width == 12)
        #expect(rect.height == 100)
    }

    @Test
    func rootUnitsNeedAContainingSizeOrIntrinsicFallback() throws {
        let root = #"width="50vmax" height="20vmin""#
        #expect(throws: (any Error).self) { try parse("", attributes: root) }
        let svg = try parse("", attributes: root + #" viewBox="0 0 260 70""#)
        #expect(svg.width == 260)
        #expect(svg.height == 70)
        let explicit = try parse("", attributes: root, viewport: .init(width: 200, height: 500))
        #expect(explicit.width == 250)
        #expect(explicit.height == 40)
    }

    @Test(arguments: ["10qpx", "1remx", "1 rem", "1 q", "4vminx", "1v", "1e38rem", "1e38in"])
    func malformedOrOverflowingInputCannotCreateGeometry(_ width: String) throws {
        let svg = try parse(#"<rect width="\#(width)" height="10"/><rect width="2" height="3"/>"#)
        #expect(svg.childElements.count == 1)
        #expect((svg.childElements.first as? DOM.Rect)?.width == 2)
    }

    @Test
    func anExplicitOuterSizeWinsOverTheFallbackForDescendants() throws {
        let svg = try parse(
            """
            <rect x="1svw" y="1lvh" width="5dvmax" height="5svmin"/>
            <rect x="1lvi" y="1dvb" width="5vw" height="5vh"/>
            """,
            attributes: #"viewBox="0 0 400 200" width="100%" height="50%""#,
            viewport: .init(width: 800, height: 400)
        )
        try #require(svg.childElements.count == 2)
        let first = try #require(svg.childElements.first as? DOM.Rect)
        #expect(first.x == 8)
        #expect(first.y == 2)
        #expect(first.width == 40)
        #expect(first.height == 10)
        let second = try #require(svg.childElements.last as? DOM.Rect)
        #expect(second.x == 8)
        #expect(second.y == 2)
        #expect(second.width == 40)
        #expect(second.height == 10)
    }

    @Test
    func parserReuseAfterAnInvalidDocumentDiscardsRootMetrics() throws {
        let parser = SwiftDrawDOM.XMLParser()
        let attrs = ["font-size": "40", "writing-mode": "vertical-rl", "width": "invalid", "height": "24"]
        let invalid = XML.Element(name: "svg", attributes: attrs)
        #expect(throws: (any Error).self) { try parser.parseSVG(invalid) }
        #expect(try parser.resolveLength("1rem", .horizontal) == 16)
        #expect(throws: (any Error).self) { try parser.resolveLength("1vw", .horizontal) }
        let next = XML.Element(name: "svg", attributes: ["width": "2rem", "height": "1rem"])
        let svg = try parser.parseSVG(next)
        #expect(svg.width == 32)
        #expect(svg.height == 16)
    }

    @Test
    func consumingQuarterMillimetersNeverEatsQuadraticCurveCommands() throws {
        let svg = try parse(#"<path d="M1 2Q3 4 5 6q7 8 9 10"/><path d="M1 2 q3 4 5 6"/>"#)
        try #require(svg.childElements.count == 2)
        #expect((svg.childElements.first as? DOM.Path)?.segments.count == 3)
        #expect((svg.childElements.last as? DOM.Path)?.segments.count == 2)
    }

    @Test
    func symbolDimensionsFromUseAreKnownBeforeDecodingItsChildren() throws {
        let svg = try parse(
            """
            <symbol id="shade"><rect x="2vw" y="2vh" width="50%" height="25%"/></symbol>
            <use href="#shade" width="25vw" height="20vh"/>
            """
        )
        let symbol = try #require(svg.childElements.first as? DOM.Symbol)
        let rect = try #require(symbol.childElements.first as? DOM.Rect)
        #expect(rect.x == 8)
        #expect(rect.y == 4)
        #expect(rect.width == 50)
        #expect(rect.height == 10)
    }

    @Test(arguments: ["-2rem", "-1px", "-1mm", "-1%", "-0.1em"])
    func negativeDrawingSizesAreRejectedBeforeRendering(_ width: String) throws {
        let root = #"width="\#(width)" height="48""#
        let viewport = SwiftDrawDOM.XMLParser.Viewport(width: 160, height: 80)
        #expect(throws: (any Error).self) { try parse("", attributes: root, viewport: viewport) }
        let svg = try parse(#"<svg \#(root)/>"#)
        let nested = try #require(svg.childElements.first as? DOM.SVG)
        #expect(nested.width == 400)
        #expect(nested.height == 48)
    }

    @Test
    func inferringTheOtherSideAvoidsIntermediateOverflow() throws {
        let svg = try parse("", attributes: #"width="400" viewBox="0 0 2e37 1e37""#)
        #expect(svg.width == 400)
        #expect(svg.height == 200)
    }
}
