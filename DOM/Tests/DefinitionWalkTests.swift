// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

@testable import SwiftDrawDOM
import Testing

struct DefinitionWalkTests {
    @Test
    func definitionWalkRestoresViewportsAndInheritedValuesBetweenBranches() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="160" height="80" color="blue">
                  <svg width="50%" height="50%" color="red" color-interpolation-filters="sRGB">
                    <defs>
                      <linearGradient id="first"><stop offset="0" stop-color="currentColor"/></linearGradient>
                      <clipPath id="inner"><rect width="50%" height="50%"/></clipPath>
                      <filter id="near"><feOffset/></filter>
                    </defs>
                    <svg width="50%" height="50%" color="green">
                      <radialGradient id="spot"><stop offset="0" stop-color="currentColor"/></radialGradient>
                      <pattern id="tile" width="1" height="1"/>
                    </svg>
                    <linearGradient id="second"><stop offset="0" stop-color="currentColor"/></linearGradient>
                  </svg>
                  <defs>
                    <linearGradient id="last"><stop offset="0" stop-color="currentColor"/></linearGradient>
                    <clipPath id="outer"><rect width="50%" height="50%"/></clipPath>
                    <filter id="far"><feOffset/></filter>
                  </defs>
                </svg>
                """
        )
        let inner = XMLParser.Viewport(width: 80, height: 40)
        let outer = XMLParser.Viewport(width: 160, height: 80)
        let small = XMLParser.Viewport(width: 40, height: 20)
        let lines = svg.defs.linearGradients
        #expect(lines.map(\.id) == ["first", "second", "last"])
        #expect(lines.map(\.viewport) == [inner, inner, outer])
        #expect(lines.map { $0.stops.first?.color } == [.keyword(.red), .keyword(.red), .keyword(.blue)])
        #expect(svg.defs.radialGradients.first?.stops.first?.color == .keyword(.green))
        #expect(svg.defs.radialGradients.first?.viewport == small)
        #expect(svg.defs.patterns.first?.viewport == small)
        #expect(svg.defs.filters.map(\.viewport) == [inner, outer])
        #expect(svg.defs.filters.map { $0.primitives.first?.colorInterpolation } == [.sRGB, .linearRGB])
        let clips = svg.defs.clipPaths.compactMap { $0.childElements.first as? DOM.Rect }
        #expect(clips.map(\.width) == [40, 80])
        #expect(clips.map(\.height) == [20, 40])
    }

    @Test
    func failedDefinitionWalkUnwindsOnlyItsOwnViewports() throws {
        let parser = XMLParser()
        let viewport = XMLParser.Viewport(width: 100, height: 50)
        parser.lengthContext.viewports = [viewport]
        let root = XML.Element(name: "svg")
        let nested = XML.Element(name: "svg", attributes: ["width": "50%", "height": "50%"])
        root.appendChild(nested)
        nested.appendChild(XML.Element(name: "linearGradient"))
        #expect(throws: (any Error).self) { try parser.parseLinearGradients(root) }
        #expect(parser.lengthContext.viewports == [viewport])
    }

    @Test
    func releasedAncestorsKeepSharedXMLAndGraphicsIntact() throws {
        let retained = XML.Element(name: "g")
        let shape = XML.Element(name: "rect")
        retained.appendChild(shape)
        let link = DOM.Anchor()
        let group = DOM.Group()
        link.childElements.append(group)
        do {
            let root = XML.Element(name: "svg")
            let middle = XML.Element(name: "g")
            root.appendChild(middle)
            middle.appendChild(retained)
            let parent = DOM.Group()
            let wrapper = DOM.Group()
            parent.childElements.append(wrapper)
            wrapper.childElements.append(link)
            withExtendedLifetime((root, parent)) {}
        }
        #expect(retained.children.first === shape)
        guard case .element(let first)? = retained.nodes.first else {
            Issue.record("Lost the shared XML element's mixed content")
            return
        }
        #expect(first === shape)
        #expect(link.childElements.first === group)
    }
}
