// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing
@testable import SwiftDrawDOM

struct ParserXMLShapeRenderingTests {
    @Test(
        arguments: [
            ("auto", .auto),
            ("optimizeSpeed", .optimizeSpeed),
            ("  CRISPedGES  ", .crispEdges),
            ("geometricPrecision", .geometricPrecision),
            ("inherit", .inherit),
            ("crisp-edges", nil),
            ("crispEdges auto", nil),
            ("crispEdges !important", nil),
            ("", nil),
        ] as [(String, DOM.ShapeRendering?)]
    )
    func presentationAttribute(value: String, expected: DOM.ShapeRendering?) throws {
        let svg = try DOM.SVG.parse(xml: #"<svg width="10" height="10" shape-rendering="\#(value)"/>"#)
        #expect(svg.attributes.shapeRendering == expected)
    }

    @Test
    func cascadesRulesInlineDeclarationsAndPriorities() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
                  <style>
                    .grid { SHAPE-RENDERING: crispEdges }
                    .smooth { shape-rendering: geometricPrecision !important }
                  </style>
                  <g class="grid" shape-rendering="auto"/>
                  <g class="grid" style="shape-rendering: optimizespeed; shape-rendering: bogus"/>
                  <g class="grid smooth" style="shape-rendering: auto"/>
                  <g class="grid smooth" style="shape-rendering: crispedges !IMPORTANT"/>
                  <g class="grid" style="shape-rendering: crisp-edges !important"/>
                  <g/>
                </svg>
                """
        )
        let hints = svg.childElements.map { DOM.presentationAttributes(for: $0, styles: svg.styles).shapeRendering }
        #expect(hints == [.crispEdges, .optimizeSpeed, .geometricPrecision, .crispEdges, .crispEdges, nil])
    }

    @Test
    func explicitInheritanceAndResetsOverrideLowerDeclarations() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="10" height="10" shape-rendering="geometricPrecision">
                  <style>
                    path { shape-rendering: crispEdges }
                    #grid { shape-rendering: INHERIT !important }
                  </style>
                  <path d="M0 0H1" id="grid" style="shape-rendering: auto"/>
                  <path d="M0 0H1" style="SHAPE-RENDERING: Unset"/>
                  <path d="M0 0H1" style="shape-rendering: initial"/>
                  <path d="M0 0H1" style="shape-rendering: auto"/>
                  <path d="M0 0H1" style="shape-rendering: revert"/>
                </svg>
                """
        )
        let hints = svg.childElements.map { DOM.presentationAttributes(for: $0, styles: svg.styles).shapeRendering }
        #expect(hints == [.inherit, .inherit, .auto, .auto, .inherit])
    }
}
