// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDrawDOM

struct ParserXMLStyleValidityTests {
    private func parse(_ body: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            data: Data(
                """
                <svg xmlns="http://www.w3.org/2000/svg" width="32" height="32">
                    \(body)
                </svg>
                """.utf8
            )
        )
    }

    @Test(arguments: [
        ("", true),
        (#"type="""#, true),
        (#"type="text/css""#, true),
        (#"type="TEXT/CsS""#, true),
        (#"type="text/unknown""#, false),
        (#"type="text/css; charset=utf-8""#, false),
    ])
    func onlyCSSStyleElementsParticipate(type: String, applied: Bool) throws {
        let svg = try parse(
            """
            <defs><style \(type)>rect { fill: green !important }</style></defs>
            <style>rect { stroke: blue }</style>
            <rect width="12" height="14" fill="navy"/>
            """
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        let attributes = DOM.presentationAttributes(for: rect, styles: svg.styles)
        #expect(attributes.fill == .color(.keyword(applied ? .green : .navy)))
        #expect(attributes.stroke == .color(.keyword(.blue)))
        #expect(svg.styles.count == (applied ? 2 : 1))
    }

    @Test(arguments: ["!important", " ! important ", " !IMPORTANT", " ! Important"])
    func priorityIsInvalidOnPresentationValues(_ priority: String) throws {
        let svg = try parse(
            """
            <rect width="12" height="14" fill="red\(priority)" stroke-width="8\(priority)"
                  opacity=".4\(priority)" stroke="blue" />
            """
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.attributes.fill == nil)
        #expect(rect.attributes.strokeWidth == nil)
        #expect(rect.attributes.opacity == nil)
        #expect(rect.attributes.stroke == .color(.keyword(.blue)))
    }

    @Test
    func inlineDeclarationsAndNonCSSStringsRetainTheirMeaning() throws {
        let svg = try parse(
            """
            <style>rect { fill: red !important }</style>
            <rect id="alert!important" width="10" height="12" style="fill: navy !important" />
            <defs>
                <linearGradient id="g">
                    <stop offset="0" stop-color="red !important" stop-opacity=".3 !important"/>
                    <stop offset="1" style="stop-color:blue !important;stop-opacity:0.5!important"/>
                </linearGradient>
            </defs>
            """
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.id == "alert!important")
        #expect(DOM.presentationAttributes(for: rect, styles: svg.styles).fill == .color(.keyword(.navy)))
        let stops = try #require(svg.defs.linearGradients.first).stops
        #expect(stops.map(\.color) == [.keyword(.black), .keyword(.blue)])
        #expect(stops.map(\.opacity) == [1, 0.5])
    }
}
