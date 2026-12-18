// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
@testable import SwiftDraw
import SwiftDrawDOM
import Testing

/// `vector-effect: non-scaling-stroke` beside the same geometry written in the units of the viewport
struct FixedStrokeDrawingTests {

    private static let shape = #"<path d="M10 10 40 10 40 30z" fill="gold" stroke="navy" stroke-width="4" "#
    private static let fixed = shape + #"vector-effect="non-scaling-stroke"/>"#

    @Test(arguments: ["scale(2)", "rotate(30) scale(2)", "matrix(0 -2 2 0 10 95)"])
    func evenScale(_ transform: String) throws {
        let drawn = try DrawnPicture(#"<g transform="\#(transform)">\#(Self.fixed)</g>"#)
        let thin = Self.shape.replacing("stroke-width=\"4\"", with: "stroke-width=\"2\"") + "/>"
        let plain = try DrawnPicture(#"<g transform="\#(transform)">\#(thin)</g>"#)
        #expect(!plain.isEmpty)
        #expect(drawn.difference(from: plain) <= 1)
    }

    @Test
    func unevenScale() throws {
        let drawn = try DrawnPicture(#"<g transform="translate(5) scale(2 .5)">\#(Self.fixed)</g>"#)
        let plain = try DrawnPicture(#"<path d="M25 5 85 5 85 15z" fill="gold" stroke="navy" stroke-width="4"/>"#)
        #expect(drawn.difference(from: plain) <= 1)
    }

    @Test
    func theViewBoxScalesNoStroke() throws {
        let drawn = try DrawnPicture(
            #"<path d="M1 2h8" stroke="black" stroke-width="3" style="vector-effect: non-scaling-stroke"/>"#,
            attributes: #"width="100" height="100" viewBox="0 0 10 10""#
        )
        #expect(try drawn == DrawnPicture(#"<path d="M10 20h80" stroke="black" stroke-width="3"/>"#))
    }

    @Test
    func dashesKeepTheirLength() throws {
        let line = #"stroke="black" stroke-width="4" stroke-dasharray="10 5" stroke-dashoffset="3""#
        let drawn = try DrawnPicture(
            #"<path d="M5 10h20v10" transform="scale(4 2)" fill="none" vector-effect="non-scaling-stroke" \#(line)/>"#
        )
        let plain = try DrawnPicture(#"<path d="M20 20h80v20" fill="none" \#(line)/>"#)
        #expect(!plain.isEmpty)
        #expect(drawn.difference(from: plain) <= 1)
    }

    @Test
    func aGradientStrokeKeepsItsSpace() throws {
        let gradient = """
            <linearGradient id="g"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient>
            """
        let line = ##"<path d="M5 5h20v20" fill="none" stroke="url(#g)""##
        let drawn = try DrawnPicture(
            #"\#(gradient)<g transform="scale(3)">\#(line) stroke-width="6" vector-effect="non-scaling-stroke"/></g>"#
        )
        let plain = try DrawnPicture(#"\#(gradient)<g transform="scale(3)">\#(line) stroke-width="2"/></g>"#)
        #expect(!plain.isEmpty)
        #expect(drawn.difference(from: plain) <= 1)
    }

    @Test
    func itIsNotInherited() throws {
        let group = #"<g transform="scale(2)" vector-effect="non-scaling-stroke">\#(Self.shape)/></g>"#
        #expect(try DrawnPicture(group) == DrawnPicture(#"<g transform="scale(2)">\#(Self.shape)/></g>"#))
    }

    @Test
    func longerDashesOfTheViewportAreCharged() throws {
        let source = """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 .001 .001">
            <path d="M0 0h.001" stroke="red" stroke-width="1" stroke-dasharray=".0001" vector-effect="non-scaling-stroke"/>
            </svg>
            """
        // ten dashes in user units, a million in the viewport
        #expect(throws: SVG.LimitError.self) {
            try SVG(parsing: Data(source.utf8), limits: .untrusted, diagnostics: { _ in })
        }
    }
}
#endif
