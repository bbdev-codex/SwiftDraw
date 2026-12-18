// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

struct ParserXMLRootSizeTests {
    private func parse(_ attributes: String, viewport: DOMXMLParser.Viewport? = nil) throws -> DOM.SVG {
        try DOM.SVG.parse(
            data: Data("<svg \(attributes)><svg viewBox=\"0 0 bad\" width=\"4\" height=\"6\"/></svg>".utf8),
            defaultViewport: viewport
        )
    }

    @Test(
        arguments: [
            "", "0 0 120", "0 0 100% 100%", "0 0 undefined undefined", "0 0 NaN NaN", "a b c d",
            "0 0 120 80 0", "{{box}}",
        ]
    )
    func invalidViewBoxCountsAsAbsent(_ viewBox: String) throws {
        let svg = try parse(#"width="120" height="80" viewBox="\#(viewBox)""#)
        #expect(svg.viewBox == nil)
        #expect(svg.width == 120)
        #expect(svg.height == 80)
        let nested = try #require(svg.childElements.first as? DOM.SVG)
        #expect(nested.viewBox == nil)
        #expect(nested.width == 4)
    }

    @Test(arguments: ["auto", "", "{{width}}", "12 px", "1e999"])
    func invalidSizeComesFromTheViewBoxOrViewport(_ value: String) throws {
        let both = #"width="\#(value)" height="\#(value)""#
        let boxed = try parse(both + #" viewBox="0 0 30 20""#)
        #expect(boxed.width == 30)
        #expect(boxed.height == 20)
        let sized = try parse(both, viewport: .init(width: 300, height: 150))
        #expect(sized.width == 300)
        #expect(sized.height == 150)
        // one valid side still sets the other through the aspect ratio
        #expect(try parse(#"width="\#(value)" height="40" viewBox="0 0 30 20""#).width == 60)
        #expect(throws: DOMXMLParser.Error.self) { try parse(both) }
    }

    @Test(arguments: ["30", "10%", "bad"])
    func positionOfTheRootHasNoEffect(_ value: String) throws {
        let svg = try parse(#"width="120" height="80" x="\#(value)" y="\#(value)""#)
        #expect(svg.x == nil)
        #expect(svg.y == nil)
    }
}
