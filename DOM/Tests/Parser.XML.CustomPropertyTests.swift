// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDrawDOM
import Testing

struct ParserXMLCustomPropertyTests {
    private func parse(_ body: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="120" height="48">
                  \(body)
                </svg>
                """
        )
    }

    private func properties(_ body: String, id: String = "target") throws -> DOM.PresentationAttributes {
        let svg = try parse(body)
        let element = try #require(svg.firstGraphicsElement(with: id))
        return DOM.presentationAttributes(for: element, styles: svg.styles)
    }

    @Test
    func diagramRulesComputeEachElementAgainstItsOwnScope() throws {
        let svg = try parse(
            """
            <style>
              :root { --series: #176d98; --Series: #6b3589; }
              .line { stroke: var(--series); fill: var(--Series); }
            </style>
            <g fill="none" stroke-width="8">
              <path id="a" class="line" d="M8 10H112"/>
              <g style="--series: #b84526"><path id="b" class="line" d="M8 24H112"/></g>
              <path id="c" class="line" style="stroke: var(--missing, rgb(42,120,40))" d="M8 38H112"/>
              <path id="d" class="line" d="M8 44H112"/>
            </g>
            """
        )
        let paints = try ["a", "b", "c", "d"].map { id in
            let path = try #require(svg.firstGraphicsElement(with: id))
            return DOM.presentationAttributes(for: path, styles: svg.styles)
        }
        #expect(
            paints.map(\.stroke) == [
                .color(.hex(23, 109, 152)), .color(.hex(184, 69, 38)),
                .color(.rgbi(42, 120, 40, 1)), .color(.hex(23, 109, 152)),
            ]
        )
        #expect(paints.allSatisfy { $0.fill == .color(.hex(107, 53, 137)) })
    }

    @Test
    func theSameRuleKeepsEachViewportsPercentageSpacing() throws {
        let svg = try parse(
            """
            <style>
              :root { --ink: red; --space:10% }
              .same {fill: var(--ink); letter-spacing:var(--space); word-spacing:20% !important}
            </style>
            <rect id="a" class="same" width="1" height="1"/>
            <svg width="40" height="20" viewBox="0 0 80 40">
              <rect id="b" class="same" width="1" height="1"/>
            </svg>
            <rect id="c" class="same" width="1" height="1"/>
            """
        )
        let attributes = try ["a", "b", "c"].map { id in
            let rect = try #require(svg.firstGraphicsElement(with: id))
            return DOM.presentationAttributes(for: rect, styles: svg.styles)
        }
        #expect(attributes.map(\.letterSpacing) == [.absolute(12), .absolute(8), .absolute(12)])
        #expect(attributes.map(\.wordSpacing) == [.absolute(24), .absolute(16), .absolute(24)])
        #expect(attributes.allSatisfy { $0.fill == .color(.keyword(.red)) })
    }

    @Test
    func aliasesAreComputedBeforeInheritanceEvenWithOnlyInlineStyles() throws {
        let attributes = try properties(
            """
            <g style="--alias:var(--base); --base:red">
              <g style="--base:blue">
                <rect id="target" width="1" height="1" style="fill:var(--alias); stroke:var(--base)"/>
              </g>
            </g>
            """
        )
        #expect(attributes.fill == .color(.keyword(.red)))
        #expect(attributes.stroke == .color(.keyword(.blue)))
    }

    @Test
    func specificityOriginAndImportanceChoosePropertyAndConsumerIndependently() throws {
        let attributes = try properties(
            """
            <style>
              #target { --sheet:blue; --accent:green !important; stroke: red }
              .mark { --accent:navy !important; --sheet:red; stroke: var(--accent) !important }
              rect.mark { --weight:5px !important; fill: var(--sheet) }
            </style>
            <rect id="target" class="mark" width="1" height="1" fill="black"
                  style="--accent:red; --weight:4px !important; stroke:blue; stroke-width:var(--weight)"/>
            """
        )
        #expect(attributes.fill == .color(.keyword(.blue)))
        #expect(attributes.stroke == .color(.keyword(.green)))
        #expect(attributes.strokeWidth == .absolute(4))
    }

    @Test(arguments: [
        "--a:var(--a)", "--a:var(--a, blue)", "--a:var(--b, red);--b:var(--a, red)",
        "--a:var(--defined, var(--a));--defined:blue",
        "--a:var(--b, var(--c));--b:var(--a);--c:var(--b, blue)",
        "--a:var(--missing)", "--a:initial",
    ])
    func invalidAndCyclicPropertiesBlockInheritanceAndUseTheConsumerFallback(_ declarations: String) throws {
        let attributes = try properties(
            """
            <g style="--a:blue">
              <rect id="target" width="2" height="2"
                    style="\(declarations);--outside:var(--a, red);fill:var(--a, green);stroke:var(--outside)"/>
            </g>
            """
        )
        #expect(attributes.fill == .color(.keyword(.green)))
        #expect(attributes.stroke == .color(.keyword(.red)))
    }

    @Test(arguments: ["inherit", "unset", "InHERit"])
    func customPropertyKeywordsReferToTheParent(_ value: String) throws {
        let attributes = try properties(
            """
            <g style="--shade:blue">
              <rect id="target" width="2" height="2" style="--shade:red;--shade:\(value);fill:var(--shade)"/>
            </g>
            """
        )
        #expect(attributes.fill == .color(.keyword(.blue)))
    }

    @Test
    func propertiesKeepExactNamesAndNestedFallbackTokens() throws {
        let attributes = try properties(
            """
            <style>
              :root { --é: red; --e\u{301}: green; --red: 42; --pair:120,40; }
              rect {
                fill: VaR(--unset, var(--é));
                color: var(--e\u{301});
                stroke: rgb(var(--red), var(--other, var(--pair)));
                stroke-dasharray: var(--empty, ) 3px var(--short, 1px);
              }
            </style>
            <rect id="target" width="2" height="2"/>
            """
        )
        #expect(attributes.fill == .color(.keyword(.red)))
        #expect(attributes.color == .keyword(.green))
        #expect(attributes.stroke == .color(.rgbi(42, 120, 40, 1)))
        #expect(attributes.strokeDashArray == [.absolute(3), .absolute(1)])
    }

    @Test
    func quotedStringsAndIdentifiersNeverBecomeExpressionsOrNewDeclarations() throws {
        let attributes = try properties(
            """
            <style>
              rect {
                --tone:red;
                --name:"var(--tone);stroke:blue";
                font-family:var(--name);
                fill: var(--tone);
                stroke:var(--missing, navy)
              }
              [fill="var(--tone)"] { color:green }
            </style>
            <rect id="var(--tone)" width="1" height="1" fill="var(--tone)"/>
            """,
            id: "var(--tone)"
        )
        #expect(attributes.fontFamily == [.name("var(--tone);stroke:blue")])
        #expect(attributes.fill == .color(.keyword(.red)))
        #expect(attributes.stroke == .color(.keyword(.navy)))
        #expect(attributes.color == .keyword(.green))
    }

    @Test(arguments: [true, false])
    func commentsAndBlocksCannotInjectOrJoinTokens(_ inline: Bool) throws {
        let declarations = """
            --word:blue; --name:'A/*literal*/var(--word)'; --payload:{x;stroke:red; y};
            font-family:var(--name); fill:var(--word); stroke-width:4px; stroke-width:5/**/px
            """
        let styles = inline ? "" : "<style>rect { \(declarations) }</style>"
        let attribute = inline ? "style=\"\(declarations)\"" : ""
        let attributes = try properties(
            """
            \(styles)
            <rect id="target" width="1" height="1" \(attribute)/>
            """
        )
        #expect(attributes.fontFamily == [.name("A/*literal*/var(--word)")])
        #expect(attributes.fill == .color(.keyword(.blue)))
        #expect(attributes.stroke == nil)
        #expect(attributes.strokeWidth == .absolute(4))
    }

    @Test
    func anEmptyValueIsDifferentFromAMissingProperty() throws {
        let attributes = try properties(
            """
            <rect id="target" width="1" height="1" style="--empty:; stroke-dasharray:4px var(--empty, 8px) 2px"/>
            """
        )
        #expect(attributes.strokeDashArray == [.absolute(4), .absolute(2)])
    }

    @Test(arguments: ["var(bogus,red)", "var(--,red)", "var(--bad name,red)", "var(--x red)", "var(--x"])
    func aMalformedFunctionDoesNotDisplaceAValidDeclaration(_ value: String) throws {
        let attributes = try properties(
            """
            <style>rect { stroke:green; fill:blue; fill:\(value) }</style>
            <rect id="target" width="1" height="1"/>
            """
        )
        #expect(attributes.fill == .color(.keyword(.blue)))
        #expect(attributes.stroke == .color(.keyword(.green)))
    }

    @Test
    func aLowerPriorityCycleCannotPoisonTheWinningDefinition() throws {
        let attributes = try properties(
            """
            <style>
              #target { --ink: green; --fill:var(--ink); fill:var(--fill); stroke:var(--ink) }
              rect { --ink:var(--fill) }
            </style>
            <rect id="target" width="1" height="1"/>
            """
        )
        #expect(attributes.fill == .color(.keyword(.green)))
        #expect(attributes.stroke == .color(.keyword(.green)))
    }

    @Test(arguments: ["var(--missing)", "var(--bad)", "var(--missing, nope)", "var(--empty)"])
    func computedValueFailuresOverrideLowerRulesAndPresentationAttributes(_ value: String) throws {
        let attributes = try properties(
            """
            <style>
              :root { --bad:nope; --empty: }
              rect { fill:red; stroke:red; opacity:.25; stroke-width:3px !important }
              .node { fill:\(value); stroke:\(value) !important; stroke-width:\(value) !important }
            </style>
            <rect id="target" class="node" width="4" height="4" fill="green" stroke="green"
                  style="stroke:blue; opacity:.3; opacity:\(value); stroke-width:10px"/>
            """
        )
        #expect(attributes.fill == nil)
        #expect(attributes.stroke == nil)
        #expect(attributes.strokeWidth == nil)
        #expect(attributes.opacity == nil)
    }

    @Test
    func failedStrokeAndShorthandValuesClearEachAffectedLonghand() throws {
        let attributes = try properties(
            """
            <style>
              rect { font:italic 11px/12px serif; marker:url(#tip); stroke-linecap:round; stroke-dasharray:2 3 }
              #target {
                font:var(--missing); marker:var(--missing); marker-end:url(#end);
                stroke-linecap:var(--missing); stroke-linejoin:var(--missing);
                stroke-miterlimit:var(--missing); stroke-dasharray:var(--missing); stroke-dashoffset:var(--missing)
              }
            </style>
            <rect id="target" width="1" height="1" stroke-linejoin="round" stroke-miterlimit="6" stroke-dashoffset="2"/>
            """
        )
        #expect(attributes.fontFamily == nil)
        #expect(attributes.fontSize == nil)
        #expect(attributes.fontWeight == nil)
        #expect(attributes.fontStyle == nil)
        #expect(attributes.lineHeight == nil)
        #expect(attributes.markerStart == nil)
        #expect(attributes.markerMid == nil)
        #expect(attributes.markerEnd == URL(string: "#end"))
        #expect(attributes.strokeLineCap == nil)
        #expect(attributes.strokeLineJoin == nil)
        #expect(attributes.strokeMiterLimit == nil)
        #expect(attributes.strokeDashArray == nil)
        #expect(attributes.strokeDashOffset == nil)
    }

    @Test
    func invalidComputedFontLonghandsResetGeometryAndTextTogether() throws {
        let svg = try parse(
            """
            <style>
              rect { font-size:40px; line-height:8px }
              #target { font-size:var(--missing); line-height:var(--invalid) }
            </style>
            <g style="font-size:12px; line-height:18px; --invalid:nope">
              <rect id="target" font-size="24px" width="2em" height="1lh"/>
            </g>
            """
        )
        let rect = try #require(svg.firstGraphicsElement(with: "target") as? DOM.Rect)
        #expect(rect.width == 24)
        #expect(rect.height == 18)
        let attributes = DOM.presentationAttributes(for: rect, styles: svg.styles)
        #expect(attributes.fontSize == nil)
        #expect(attributes.lineHeight == nil)
    }

    @Test
    func invalidComputedLabelPaintInheritsFromTheSurroundingLabel() throws {
        let svg = try parse(
            """
            <style>span { color:red; opacity:.3 }</style>
            <foreignObject width="100" height="42"><span xmlns="http://www.w3.org/1999/xhtml"
                style="color:var(--missing);opacity:var(--missing)">A</span></foreignObject>
            """
        )
        let object = try #require(svg.childElements.first as? DOM.ForeignObject)
        let container = try #require(object.content)
        #expect(container.children.count == 1)
        guard case .element(let label) = container.children.first else {
            Issue.record("Expected an XHTML label")
            return
        }
        #expect(label.color == nil)
        #expect(label.opacity == 1)
    }

    @Test
    func lowerComputedFailuresDoNotMaskLaterValidDeclarations() throws {
        let attributes = try properties(
            """
            <style>
              rect { fill:var(--missing); fill:green; stroke:var(--missing) !important; opacity:var(--missing) }
              #target { stroke:blue !important; fill:bad; opacity:.75 }
            </style>
            <rect id="target" width="4" height="4" fill="red" stroke="red" opacity=".4"/>
            """
        )
        #expect(attributes.fill == .color(.keyword(.green)))
        #expect(attributes.stroke == .color(.keyword(.blue)))
        #expect(attributes.opacity == 0.75)
    }

    @Test
    func inheritedStyleChangesCannotLeakBetweenDocumentsParsedWithTheSameParser() throws {
        let parser = DOMXMLParser()
        func read(_ style: String) throws -> DOM.Fill? {
            let xml = """
                <svg width="1" height="1" style="\(style)">
                  <rect width="1" height="1" fill="var(--shade, blue)"/>
                </svg>
                """
            let document = try XML.SAXParser.parse(data: Data(xml.utf8))
            let svg = try parser.parseSVG(document)
            let rect = try #require(svg.childElements.first)
            return rect.attributes.fill
        }
        #expect(try read("--shade:red") == .color(.keyword(.red)))
        #expect(try read("") == .color(.keyword(.blue)))
    }

    @Test
    func substitutionPrecedesShorthandExpansionAndPreservesSubsequentDeclarations() throws {
        let attributes = try properties(
            """
            <style>
              :root { --font: italic 13px/18px serif; --tip: url(#end); --size: 3; --paint: blue }
              rect {
                font: var(--font); font-size:14px; marker:var(--tip); marker-mid:none;
                stroke-width:var(--size)px; stroke-width:2px;
                fill:var(--paint); fill:red;
                stroke: red; stroke:var(--paint);
              }
            </style>
            <rect id="target" width="4" height="4"/>
            """
        )
        #expect(attributes.fontStyle == .italic)
        #expect(attributes.fontSize == .length(14))
        if case .length(let height) = attributes.lineHeight {
            #expect(height == .absolute(18))
        } else {
            Issue.record("The substituted font shorthand did not set the line height")
        }
        #expect(attributes.markerStart == URL(string: "#end"))
        #expect(attributes.markerEnd == URL(string: "#end"))
        #expect(attributes.markerMid == DOM.noneURL)
        #expect(attributes.strokeWidth == .absolute(2))
        #expect(attributes.fill == .color(.keyword(.red)))
        #expect(attributes.stroke == .color(.keyword(.blue)))
    }

    @Test
    func xmlPaintAndGradientStopsUseComputedValuesWithoutAStyleElement() throws {
        let svg = try parse(
            """
            <g style="--source:url(#paint); --shade:red; --alpha:50%">
              <linearGradient id="paint" color="var(--shade)">
                <stop offset="0" stop-color="currentColor" stop-opacity="var(--alpha)"/>
                <stop offset="1" style="stop-color:var(--other, blue)"/>
              </linearGradient>
              <rect id="target" fill="var(--source)" stroke="var(--shade)" width="1" height="1"/>
            </g>
            """
        )
        let rect = try #require(svg.firstGraphicsElement(with: "target"))
        let paint = try #require(URL(string: "#paint"))
        #expect(rect.attributes.fill == .url(paint))
        #expect(rect.attributes.stroke == .color(.keyword(.red)))
        let stops = try #require(svg.defs.linearGradients.first).stops
        #expect(stops.map(\.color) == [.keyword(.red), .keyword(.blue)])
        #expect(stops.map(\.opacity) == [0.5, 1])
    }

    @Test(arguments: [true, false])
    func failedComputedStopsResetTheirPresentationAttributes(_ inline: Bool) throws {
        let rule = "stop-color:var(--missing); stop-opacity:var(--bad)"
        let sheet = inline ? "" : "<style>stop { \(rule) }</style>"
        let style = inline ? "style='\(rule)'" : ""
        let svg = try parse(
            """
            \(sheet)
            <linearGradient id="paint" style="--bad:nope">
              <stop offset="0" stop-color="red" stop-opacity=".2" \(style)/>
            </linearGradient>
            """
        )
        let stop = try #require(svg.defs.linearGradients.first?.stops.first)
        #expect(stop.color == .keyword(.black))
        #expect(stop.opacity == 1)
    }

    @Test
    func htmlInheritsComputedAliasesAndCanOverrideOtherProperties() throws {
        let svg = try parse(
            """
            <style>
              :root { --label:var(--base); --base:green; --box:12px }
              .label { --base:red; --loop:var(--loop); color: var(--label);
                       padding: var(--box) var(--loop, 3px); background: var(--base) }
            </style>
            <foreignObject width="100" height="42">
              <div xmlns="http://www.w3.org/1999/xhtml" class="label">A</div>
            </foreignObject>
            """
        )
        let object = try #require(svg.childElements.first as? DOM.ForeignObject)
        let container = try #require(object.content)
        let labels = container.children.compactMap { node -> DOM.Label? in
            if case .element(let child) = node { return child }
            return nil
        }
        let label = try #require(labels.first)
        #expect(label.color == .keyword(.green))
        #expect(label.background == .keyword(.red))
        #expect(label.padding.top == .absolute(12))
        #expect(label.padding.right == .absolute(3))
    }
}
