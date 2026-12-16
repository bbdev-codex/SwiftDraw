// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

@testable import SwiftDrawDOM
import Testing

struct ParserXMLMediaTests {
    private func properties(_ sheets: String) throws -> DOM.PresentationAttributes {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="120" height="48">
                  \(sheets)
                  <rect width="24" height="12"/>
                </svg>
                """
        )
        let rect = try #require(svg.childElements.first)
        return DOM.presentationAttributes(for: rect, styles: svg.styles)
    }

    @Test(
        arguments: [
            ("screen", true), ("ALL", true), ("only SCREEN", true), ("print, screen", true),
            ("not print", true), ("not speech", true), ("not all", false), ("print", false), ("speech", false),
            ("screen and (width: 12px)", false), ("(unknown:screen, print)", false), ("only not screen", false),
        ] as [(String, Bool)]
    )
    func styleAndMediaRuleUseTheSameScreenSelection(query: String, active: Bool) throws {
        let attributes = try properties(
            """
            <style media="\(query)">rect { fill: red }</style>
            <style>@media \(query) { rect { stroke: blue } }</style>
            """
        )
        #expect(attributes.fill == (active ? .color(.keyword(.red)) : nil))
        #expect(attributes.stroke == (active ? .color(.keyword(.blue)) : nil))
    }

    @Test
    func onlyActiveNestedRulesAffectSourceOrderAndPriority() throws {
        let attributes = try properties(
            """
            <style media="">
              rect { fill: red }
              @media screen {
                @media all { rect { fill: green; stroke: red !important } }
                @media print { rect { fill: yellow !important } }
              }
              @media print { @media screen { rect { stroke: blue !important } } }
              rect { stroke: blue; opacity: .5 }
            </style>
            <style media="print">rect { fill: blue !important }</style>
            """
        )
        #expect(attributes.fill == .color(.keyword(.green)))
        #expect(attributes.stroke == .color(.keyword(.red)))
        #expect(attributes.opacity == 0.5)
    }

    @Test
    func nestedMediaRulesDoNotRecurseOrReparseTheRemainingInput() throws {
        let nested =
            String(repeating: "@media screen {", count: 1024) + "rect{fill:green}"
            + String(repeating: "}", count: 1024)
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 200_000
        let attributes = try SVGResourceBudget.run(configuration: limits) {
            try properties("<style>\(nested)</style>")
        }
        #expect(attributes.fill == .color(.keyword(.green)))
        limits.maxWork = 40_000
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 40_000)) {
            try SVGResourceBudget.run(configuration: limits) {
                _ = try properties("<style>\(nested)</style>")
            }
        }
    }

    @Test
    func inactiveFontFacesAreExcludedAlongsideTheirRules() throws {
        let faces = try XMLParser.parseFontFaceEntries(
            """
            @media print { @font-face { font-family: Print; src: local('Times') } }
            @media screen { @font-face { font-family: Screen; src: local('Times') } }
            @font-face { font-family: Both; src: local('Times') }
            """
        )
        #expect(try faces.map { try $0.get()["font-family"] } == ["Screen", "Both"])
    }
}
