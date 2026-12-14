// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing
@testable import SwiftDrawDOM

struct ParserXMLPathLengthTests {
    private func parse(_ body: String) throws -> DOM.GraphicsElement {
        let document = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">\(body)</svg>
                """
        )
        return try #require(document.childElements.first)
    }

    @Test(
        arguments: [
            #"path d="M0 0H10""#,
            #"line x2="10""#,
            #"rect width="10" height="10""#,
            #"circle r="5""#,
            #"ellipse rx="5" ry="3""#,
            #"polygon points="0,0 10,0 10,10""#,
            #"polyline points="0,0 10,0 10,10""#,
        ]
    )
    func geometryKeepsItsAuthoredLength(_ geometry: String) throws {
        let element = try parse(#"<\#(geometry) pathLength=" 1.75e1 "/>"#)
        #expect(element.pathLength == 17.5)
    }

    @Test
    func zeroIsDistinctFromMissing() throws {
        let parent = try #require(
            parse(#"<g pathLength="10"><line x2="20" pathLength="0"/><line x2="40"/></g>"#) as? DOM.Group
        )
        #expect(parent.pathLength == nil)
        #expect(parent.childElements.map(\.pathLength) == [0, nil])
    }

    @Test(arguments: ["-1", "1px", "5%", "NaN", "1e999", "2 3", ""])
    func invalidLengthKeepsTheGeometry(_ value: String) throws {
        let element = try parse(#"<line x2="10" pathLength="\#(value)"/>"#)
        #expect(element is DOM.Line)
        #expect(element.pathLength == nil)
    }
}
