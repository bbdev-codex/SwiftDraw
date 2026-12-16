// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeLabelFlowTests {
    private typealias Layout = LayerTree.Builder.LabelLayout

    /// Inspect the runs before Core Text reorders bidirectional text or merges adjacent glyphs.
    private func input(_ body: String) throws -> (DOM.Label, Layout.Style) {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="200" height="80">
                  <foreignObject id="label" width="200" height="80"><div
                    xmlns="http://www.w3.org/1999/xhtml">\(body)</div></foreignObject>
                </svg>
                """
        )
        let object = try #require(svg.firstGraphicsElement(with: "label") as? DOM.ForeignObject)
        let container = try #require(object.content)
        let elements = container.children.compactMap { node -> DOM.Label? in
            if case .element(let element) = node { return element }
            return nil
        }
        let div = try #require(elements.first)
        let state = LayerTree.Builder.State()
        let style = Layout.Style(
            document: LayerTree.Builder(svg: svg).document,
            metrics: state.metrics,
            color: state.color,
            spacing: state.letterSpacing,
            visible: true,
            language: "en"
        )
        return (div, try style.inheriting(div))
    }

    @Test
    func nestedSpansCloseInReverseOrderWithTheirOwnDirectionalEdges() throws {
        let (div, style) = try input(
            """
            A <span dir="rtl" lang="ar" style="margin:0 2px 0 1px;padding:0 4px 0 3px">B\
            <span dir="ltr" lang="fr" style="margin:0 6px 0 5px;padding:0 8px 0 7px">C</span>D</span>E
            """
        )
        var flow = Layout.Flow()
        try flow.collect(div.children, style: style, width: 200)
        flow.flush()
        try #require(flow.items.count == 1)
        guard case .inline(let paragraph) = flow.items[0] else {
            Issue.record("Expected one inline paragraph")
            return
        }
        let runs = paragraph.runs
        let text = runs.filter { $0.spacer == nil }.map(\.text).joined()
        #expect(text == "A \u{2067}B\u{2066}C\u{2069}D\u{2069}E")
        let spacers = runs.filter { $0.spacer != nil }
        let widths = spacers.compactMap(\.spacer)
        let expected: [Float] = [2, 4, 5, 7, 8, 6, 3, 1]
        #expect(widths.elementsEqual(expected, by: { $0.isApproximately($1, tolerance: 0.001) }))
        let owners = spacers.compactMap(\.style.language)
        #expect(owners == ["en", "ar", "ar", "fr", "fr", "ar", "ar", "en"])
        let controls = runs.filter { !$0.style.visible }.compactMap(\.style.language)
        #expect(controls == ["en", "ar", "ar", "en"])
    }

    @Test
    func aBlockBreakKeepsInlineAncestorsOpenUntilTheirLastChild() throws {
        let (div, style) = try input(
            """
            A<span lang="fr" style="padding-right:7px">B<div>C</div>\
            <span><span style="display:inline-block">Q</span></span>D</span>E
            """
        )
        var flow = Layout.Flow()
        try flow.collect(div.children, style: style, width: 200)
        flow.flush()
        try #require(flow.items.count == 3)
        guard case .inline(let first) = flow.items[0],
            case .block(_, let inherited) = flow.items[1],
            case .inline(let last) = flow.items[2]
        else {
            Issue.record("Expected one block between two inline paragraphs")
            return
        }
        #expect(first.runs.map(\.text).joined() == "AB")
        #expect(inherited.language == "fr")
        try #require(last.runs.count == 4)
        #expect(last.runs[0].box?.display == .inlineBlock)
        #expect(last.runs[1].text == "D")
        let gap = try #require(last.runs[2].spacer)
        #expect(gap.isApproximately(7, tolerance: 0.001))
        #expect(last.runs[3].text == "E")
        #expect(last.runs.compactMap(\.style.language) == ["fr", "fr", "fr", "en"])
    }

    @Test
    func resumingSpansSpendsEachTextByteOnce() throws {
        let (div, style) = try input("A<span>B<span>C</span>D</span>E")
        func collect(limit: Int) throws {
            var limits = SVG.Limits()
            limits.maxWork = limit
            try SVGExecution.run(limits: limits) {
                var flow = Layout.Flow()
                try flow.collect(div.children, style: style, width: 200)
                flow.flush()
            }
        }
        try collect(limit: 5)
        #expect(throws: SVG.LimitError(resource: .work, limit: 4)) {
            try collect(limit: 4)
        }
    }
}
#endif
