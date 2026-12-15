// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDrawDOM

struct ParserXMLForeignObjectTests {
    private func parse(_ body: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            data: Data(
                """
                <svg xmlns="http://www.w3.org/2000/svg" width="200" height="100" id="diagram">
                    \(body)
                </svg>
                """.utf8
            )
        )
    }

    private func object(_ body: String) throws -> DOM.ForeignObject {
        let svg = try parse(
            """
            <foreignObject width="50%" height="80%">
                \(body)
            </foreignObject>
            """
        )
        return try #require(svg.childElements.first as? DOM.ForeignObject)
    }

    private func elements(in label: DOM.Label) -> [DOM.Label] {
        label.children.compactMap { node in
            if case .element(let child) = node { return child }
            return nil
        }
    }

    @Test
    func stylesheetAndInlineCSSCascadeAcrossNamespaces() throws {
        let svg = try parse(
            """
            <style>
                #diagram { text-align: center; --ink: #231144 }
                foreignObject { x: 12px; width: 75%; height: 50px }
                #diagram .edgeLabel p:first-child { color: var(--ink) !important; margin: 0 }
                p { font-size: 14px }
                .edgeLabel p { padding: 1em 4px 10% }
            </style>
            <foreignObject width="10" height="10" y="4" style="height: 80%">
                <div xmlns="http://www.w3.org/1999/xhtml" class="edgeLabel">
                  <p style="padding-right: 6px; color: red; font-size: 18px">Read</p>
                  <p>Watch</p>
                </div>
            </foreignObject>
            """
        )
        let object = try #require(svg.childElements.first as? DOM.ForeignObject)
        #expect(object.x == 12)
        #expect(object.y == 4)
        #expect(object.width == 150)
        #expect(object.height == 80)
        let root = try #require(object.content)
        #expect(root.align == .center)
        let container = try #require(elements(in: root).first)
        let first = try #require(elements(in: container).first)
        let last = try #require(elements(in: container).last)
        #expect(first.color == .hex(35, 17, 68))
        #expect(first.margin.top == .absolute(0))
        #expect(first.padding.top == .em(1))
        #expect(first.padding.left == .absolute(4))
        #expect(first.padding.right == .absolute(6))
        #expect(first.padding.bottom == .percentage(10))
        #expect(first.fontSize == .length(18))
        #expect(last.fontSize == .length(14))
        #expect(last.margin.top == .em(1))
        #expect(last.color == nil)
    }

    @Test
    func flexItemsUseTheWinningDisplayAndKeepTheirOwnInlineContent() throws {
        let svg = try parse(
            """
            <style>
              #diagram .column { display:inline-flex !important }
              .column .nested { display:inline-flex !important }
              .column .hidden { display:none !important }
            </style>
            <foreignObject width="200" height="100">
              <div xmlns="http://www.w3.org/1999/xhtml" class="column" style="display:block">
                <span><i>A</i></span>
                <span style="display:inline-block;width:24px">B</span>
                <span style="display:table-cell">C</span>
                <span class="nested" style="display:inline"><span>D</span></span>
                <span class="hidden" style="display:flex">E</span>
              </div>
            </foreignObject>
            """
        )
        let object = try #require(svg.childElements.first as? DOM.ForeignObject)
        let root = try #require(object.content)
        let column = try #require(elements(in: root).first)
        #expect(column.display == .inlineFlex)
        let items = elements(in: column)
        try #require(items.count == 4)
        #expect(items.map(\.display) == [.block, .block, .block, .flex])
        #expect(items[1].width == .absolute(24))
        #expect(elements(in: items[0]).first?.display == .inline)
        #expect(elements(in: items[0]).first?.fontStyle == .italic)
        #expect(elements(in: items[3]).first?.display == .block)
    }

    @Test
    func onlyDocumentWhitespaceDisappearsBetweenFlexItems() throws {
        let foreign = try object(
            """
            <div xmlns="http://www.w3.org/1999/xhtml" style="display:flex;white-space:pre">
                <span>A</span>&#x9;<span>B</span>&#xa0;<span>C</span> D
            </div>
            """
        )
        let root = try #require(foreign.content)
        let row = try #require(elements(in: root).first)
        let text = row.children.compactMap { node -> String? in
            if case .text(let value) = node { return value }
            return nil
        }
        #expect(text == ["\u{a0}", " D\n"])
    }

    @Test(
        arguments: [
            ("row", "flex-start", "self-end", false, false),
            ("row-reverse", "start", "flex-end", false, true),
            ("column", "left", "end", true, false),
            ("column-reverse", "right", "self-start", true, true),
        ] as [(String, String, String, Bool, Bool)]
    )
    func flexEdgesSurviveUntilTheInheritedDirectionIsKnown(
        _ flow: String,
        main: String,
        cross: String,
        column: Bool,
        reversed: Bool
    ) throws {
        let svg = try parse(
            """
            <style>
                #diagram .items {
                    justify-content: \(main) !important;
                    align-items: \(cross);
                    flex-direction: \(flow.uppercased());
                }
            </style>
            <foreignObject width="200" height="100">
                <div xmlns="http://www.w3.org/1999/xhtml" dir="rtl">
                    <div class="items" style="display:flex;justify-content:center;align-items:left;flex-direction:bad">
                        <span dir="ltr">A</span><span>B</span>
                    </div>
                </div>
            </foreignObject>
            """
        )
        let object = try #require(svg.childElements.first as? DOM.ForeignObject)
        let root = try #require(object.content)
        let outer = try #require(elements(in: root).first)
        let container = try #require(elements(in: outer).first)
        #expect(outer.direction == .rtl)
        #expect(container.direction == nil)
        #expect(container.flexDirection.isColumn == column)
        #expect(container.flexDirection.isReversed == reversed)
        #expect(container.justifyContent.rawValue == main)
        #expect(container.alignItems.rawValue == cross)
        #expect(elements(in: container).map(\.direction) == [.ltr, nil])
    }

    @Test
    func xhtmlDoesNotAffectSurroundingSVG() throws {
        let svg = try parse(
            """
            <foreignObject width="10" height="10">
                <div xmlns="http://www.w3.org/1999/xhtml">
                    <style>rect {fill:red}</style>
                    <svg xmlns="http://www.w3.org/2000/svg"><rect width="4" height="4" id="r"/></svg>
                </div>
            </foreignObject>
            <rect id="r" width="10" height="12"/>
            <div xmlns="http://www.w3.org/1999/xhtml"><rect width="8" height="8"/></div>
            """
        )
        #expect(svg.childElements.count == 2)
        let label = try #require(svg.childElements.first as? DOM.ForeignObject)
        #expect(label.unsupportedReason != nil)
        #expect(label.content == nil)
        #expect(svg.styles.isEmpty)
        let rect = try #require(svg.childElements.last as? DOM.Rect)
        #expect(rect.width == 10)
        #expect(svg.elementsByID?["r"] === rect)
    }

    @Test
    func prefixedXHTMLPreservesMixedTextAndMarkup() throws {
        let foreign = try object(
            """
            <h:div xmlns:h="http://www.w3.org/1999/xhtml">A&amp;B<h:b>一</h:b><h:br/>👩🏽‍🚀</h:div>
            """
        )
        let root = try #require(foreign.content)
        let label = try #require(elements(in: root).first)
        try #require(label.children.count == 4)
        guard case .text("A&B") = label.children[0],
            case .element(let bold) = label.children[1],
            case .text("一")? = bold.children.first,
            case .lineBreak = label.children[2],
            case .text("👩🏽‍🚀") = label.children[3]
        else {
            Issue.record("Unexpected XHTML content")
            return
        }
        #expect(bold.fontWeight == .bolder)
    }

    @Test(arguments: ["16px/1.5", "16px /1.5", "16px/ 1.5", "16px / 1.5"])
    func keepsLineHeightFromFontShorthand(_ size: String) throws {
        let foreign = try object(
            """
            <div xmlns="http://www.w3.org/1999/xhtml" style="font:italic 700 \(size) Helvetica">Test</div>
            """
        )
        let root = try #require(foreign.content)
        let label = try #require(elements(in: root).first)
        #expect(label.fontStyle == .italic)
        #expect(label.fontSize == .length(16))
        #expect(label.fontWeight == .number(700))
        #expect(label.fontFamily == [.name("Helvetica")])
        guard case .multiplier(1.5) = label.lineHeight else {
            Issue.record("Expected unitless line height")
            return
        }
    }

    @Test
    func invisibleUnsupportedContentDoesNotDiscardAVisibleLabel() throws {
        let foreign = try object(
            """
            <div xmlns="http://www.w3.org/1999/xhtml">Keep<span hidden="">ignore</span>
              <img src="never-read" style="display:none"/>
            </div>
            """
        )
        let root = try #require(foreign.content)
        let label = try #require(elements(in: root).first)
        #expect(elements(in: label).isEmpty)
    }

    @Test(arguments: [
        "display:grid;display:block",
        "position:absolute;position:static",
        "transform:scale(2);transform:none",
        "background:url(ignored);background:#fff",
        "background-image:url(ignored);background-image:none",
        "writing-mode:vertical-rl;writing-mode:horizontal-tb",
    ])
    func onlyEffectiveLayoutDeclarationsAffectFallback(_ style: String) throws {
        let label = try object(
            """
            <div xmlns="http://www.w3.org/1999/xhtml" style="\(style)">Keep</div>
            """
        )
        #expect(label.unsupportedReason == nil)
        #expect(label.content != nil)
    }

    @Test
    func hiddenSubtreesAreIgnoredAfterTheCascade() throws {
        let svg = try parse(
            """
            <style>.hidden { display:none !important }</style>
            <foreignObject width="200" height="100">
              <div xmlns="http://www.w3.org/1999/xhtml">Keep<img style="position:absolute;display:none"/>
                <div class="hidden" style="display:grid;transform:scale(2)"><img src="ignored"/></div>
              </div>
            </foreignObject>
            """
        )
        let object = try #require(svg.childElements.first as? DOM.ForeignObject)
        let root = try #require(object.content)
        let label = try #require(elements(in: root).first)
        #expect(elements(in: label).isEmpty)
        #expect(object.warning == nil)
    }

    @Test
    func unsupportedTextShadowsWarnWithoutDroppingText() throws {
        let label = try object(
            """
            <div xmlns="http://www.w3.org/1999/xhtml" style="text-shadow:0 1px #fff">Keep</div>
            """
        )
        #expect(label.warning != nil)
        #expect(label.content != nil)
    }

    @Test(arguments: [
        "<script>bad()</script>",
        "<img src='file:///not-read.png'/>",
        "<iframe src='https://example.com'/>",
        "<video/>",
        "<div style='background-image:url(external.png)'/>",
        "<div style='background:image-set(&quot;ignored&quot; 1x)'/>",
        "<span style='display:grid'>text</span>",
        "<span style='display:none;display:grid'>text</span>",
        "<span style='background:url(ignored);background-color:#fff'>text</span>",
        "<span style='position:ABSOLUTE'>text</span>",
    ])
    func rejectsUnsupportedLabels(_ content: String) throws {
        try assertUnsupported(content)
    }

    enum Limit: CaseIterable { case text, elements, nesting }

    @Test(arguments: Limit.allCases)
    func rejectsOversizedLabels(_ limit: Limit) throws {
        switch limit {
        case .text: try assertUnsupported(String(repeating: "x", count: 65537))
        case .elements: try assertUnsupported(String(repeating: "<br/>", count: 1025))
        case .nesting: try assertUnsupported(String(repeating: "<b>", count: 36) + String(repeating: "</b>", count: 36))
        }
    }

    private func assertUnsupported(_ content: String) throws {
        let label = try object(
            """
            <div xmlns="http://www.w3.org/1999/xhtml">Visible\(content)</div>
            """
        )
        #expect(label.content == nil)
        #expect(label.unsupportedReason != nil)
    }
}
