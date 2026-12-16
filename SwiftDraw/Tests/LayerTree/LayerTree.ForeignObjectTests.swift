// SwiftDraw fork • Native labels in foreignObject. See LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct ForeignObjectTests {
    private func layer(_ body: String) throws -> LayerTree.Layer {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="160" height="100" font-family="Helvetica">
                  \(body)
                </svg>
                """
        )
        return LayerTree.Builder(svg: svg).makeLayer()
    }

    private func runs(in layer: LayerTree.Layer) -> [LayerTree.GlyphRun] {
        layer.contents.flatMap { item -> [LayerTree.GlyphRun] in
            switch item {
            case .glyphs(let run): return [run]
            case .layer(let child): return runs(in: child)
            default: return []
            }
        }
    }

    private func plainText(in layer: LayerTree.Layer) -> String {
        layer.contents.map { item -> String in
            switch item {
            case .text(let text, _, _): return text
            case .layer(let child): return plainText(in: child)
            default: return ""
            }
        }.joined()
    }

    #if canImport(CoreText) && canImport(ImageIO)
    @Test(arguments: [("2", "", Float(24)), ("150%", "", 30), ("1.5", ";line-height:1.25lh", 37.5)])
    func lineHeightInheritsAcrossTheNamespaceBoundary(_ inherited: String, _ local: String, _ height: Float) throws {
        let tree = try layer(
            """
            <foreignObject width="140" height="132" style="font-size:20px;line-height:\(inherited)">
              <div xmlns="http://www.w3.org/1999/xhtml" style="font-size:12px\(local)">X<br/>X<br/>X</div>
            </foreignObject>
            """
        )
        let points = glyphPositions(in: tree)
        try #require(points.count == 3)
        // WebKit rounds each baseline after layout. A 37.5px pitch advances
        // by 37 and then 38 pixels here. The two-line distance retains the fraction.
        #expect((points[1].y - points[0].y).isApproximately(height.rounded(.down), tolerance: 0.001))
        #expect((points[2].y - points[1].y).isApproximately(height.rounded(.up), tolerance: 0.001))
        #expect(((points[2].y - points[0].y) / 2).isApproximately(height, tolerance: 0.001))
    }

    @Test
    func labelLanguageInheritsAcrossTheNamespaceBoundary() throws {
        let tree = try layer(
            """
            <foreignObject width="140" height="60" xml:lang="ja">
              <div xmlns="http://www.w3.org/1999/xhtml" style="font-size:22px">骨<span lang="zh-Hant">骨</span>骨</div>
            </foreignObject>
            """
        )
        let shaped = runs(in: tree)
        let expected = ["ja", "zh-Hant", "ja"].flatMap { language in
            let attributes = LayerTree.TextAttributes(
                color: .black,
                font: [.name("Helvetica")],
                size: 22,
                anchor: .start,
                baseline: .auto,
                language: language
            )
            return LayerTree.Builder.makeShapedText("骨", with: attributes)
        }
        #expect(shaped.flatMap(\.glyphs) == expected.flatMap(\.glyphs).map(\.glyph))
        #expect(shaped.map(\.fontName) == expected.map(\.fontName))
    }

    @Test
    func drawsInlineHTMLLabels() throws {
        let tree = try layer(
            """
            <foreignObject x="10" y="20" width="120" height="60">
              <div xmlns="http://www.w3.org/1999/xhtml"><strong>Read</strong><br/><i>Wait</i></div>
            </foreignObject>
            """
        )
        let glyphs = runs(in: tree)
        #expect(glyphs.flatMap(\.glyphs).count == 8)
        #expect(glyphs.first?.attributes.weight == 700)
        #expect(glyphs.last?.attributes.isItalic == true)
    }

    @Test
    func picksOneSwitchBranch() throws {
        let tree = try layer(
            """
            <switch>
              <foreignObject width="140" height="60" requiredExtensions="http://www.w3.org/1999/xhtml">
                <div xmlns="http://www.w3.org/1999/xhtml">Read</div>
              </foreignObject>
              <text x="20" y="30">fallback</text>
            </switch>
            """
        )
        #expect(runs(in: tree).flatMap(\.glyphs).count == 4)
        #expect(plainText(in: tree).isEmpty)
    }

    private func glyphPositions(
        in layer: LayerTree.Layer,
        matrix: LayerTree.Transform.Matrix = .identity
    ) -> [LayerTree.Point] {
        let transform = layer.transform.toMatrix().concatenated(matrix)
        return layer.contents.flatMap { item -> [LayerTree.Point] in
            switch item {
            case .glyphs(let run): return run.positions.map { transform.transform(point: $0) }
            case .layer(let child): return glyphPositions(in: child, matrix: transform)
            default: return []
            }
        }
    }

    private func countImages(in layer: LayerTree.Layer) -> Int {
        layer.contents.reduce(into: 0) { count, item in
            switch item {
            case .image: count += 1
            case .layer(let child): count += countImages(in: child)
            default: break
            }
        }
    }

    private func label(_ content: String, style: String, width: Int = 130) throws -> LayerTree.Layer {
        try layer(
            """
            <foreignObject x="10" y="5" width="\(width)" height="80">
              <div xmlns="http://www.w3.org/1999/xhtml" style="\(style)">\(content)</div>
            </foreignObject>
            """
        )
    }

    @Test(arguments: ["flex", "inline-flex"], ["nowrap", "pre"])
    func centersEachInlineChildOfAFlexColumnAtItsOwnWidth(_ display: String, _ spacing: String) throws {
        let tree = try label(
            """
            <span style="width:44px">A</span>
            <span style="width:24px">A</span>
            """,
            style: """
                display:\(display);flex-direction:column;width:100%;align-items:center;
                font-size:14px;line-height:20px;white-space:\(spacing)
                """
        )
        let positions = glyphPositions(in: tree)
        try #require(positions.count == 2)
        // The viewport starts at x = 10 and is 130 units wide.
        #expect(positions[0].x.isApproximately(53, tolerance: 0.001))
        #expect(positions[1].x.isApproximately(63, tolerance: 0.001))
        #expect((positions[1].y - positions[0].y).isApproximately(20, tolerance: 0.001))
    }

    @Test
    func overridingFlexWithBlockKeepsAdjacentSpansInline() throws {
        let tree = try label(
            """
            <span style="width:80px;opacity:0.5">A<i>B</i></span><span>C</span>
            """,
            style: "display:flex;display:block;flex-direction:column;font-size:14px;line-height:20px"
        )
        let points = glyphPositions(in: tree)
        try #require(points.count == 3)
        #expect(points[1].y.isApproximately(points[0].y, tolerance: 0.001))
        #expect(points[2].y.isApproximately(points[0].y, tolerance: 0.001))
        #expect(points[2].x > points[1].x && points[2].x < 45)
        let glyphs = runs(in: tree)
        let italic = try #require(glyphs.first { $0.attributes.isItalic })
        #expect(italic.attributes.color == LayerTree.Color.black.withAlpha(0.5))
        #expect(glyphs.last?.attributes.color == .black)
    }

    private func flexItems(_ css: String, direction: String = "rtl") throws -> LayerTree.Layer {
        try label(
            """
            <div dir="\(direction)">
              <div style="display:flex;width:100%;height:60px;\(css)">
                <span dir="ltr" style="width:44px;min-width:44px">A</span>
                <span style="width:24px;min-width:24px">B</span>
              </div>
            </div>
            """,
            style: "font-size:14px;line-height:20px;text-align:left"
        )
    }

    @Test(
        arguments: [
            ("", 96, 72),
            ("justify-content:flex-start", 96, 72),
            ("justify-content:flex-end", 34, 10),
            ("justify-content:left", 34, 10),
            ("justify-content:right", 96, 72),
            ("justify-content:center", 65, 41),
            ("flex-direction:row-reverse", 10, 54),
            ("flex-direction:row-reverse;justify-content:start", 72, 116),
            ("flex-direction:row-reverse;justify-content:end", 10, 54),
            ("flex-direction:row-reverse;justify-content:flex-end", 72, 116),
            ("flex-direction:row-reverse;justify-content:right", 72, 116),
            // 58 units inside the padding, 68 units of minimum item widths.
            ("box-sizing:border-box;padding:0 22px 0 50px;justify-content:unsafe center", 79, 55),
        ] as [(String, Float, Float)]
    )
    func rtlRowPlacesEachItemWithoutReversingSourceOrder(_ css: String, first: Float, second: Float) throws {
        let tree = try flexItems(css)
        let points = glyphPositions(in: tree)
        try #require(points.count == 2)
        #expect(points[0].x.isApproximately(first, tolerance: 0.001))
        #expect(points[1].x.isApproximately(second, tolerance: 0.001))
        #expect(points[1].y.isApproximately(points[0].y, tolerance: 0.001))
        let control = try flexItems("", direction: "ltr")
        #expect(runs(in: tree).flatMap(\.glyphs) == runs(in: control).flatMap(\.glyphs))
    }

    @Test(
        arguments: [
            ("column;align-items:flex-start", 96, 116, 0, 20),
            ("column;align-items:flex-end", 10, 10, 0, 20),
            ("column;align-items:center", 53, 63, 0, 20),
            ("column;align-items:self-start", 10, 116, 0, 20),
            ("column;align-items:self-end", 96, 10, 0, 20),
            ("column-reverse;align-items:flex-start", 96, 116, 40, 20),
            ("column-reverse;justify-content:flex-end", 96, 116, 20, 0),
            ("column-reverse;justify-content:start", 96, 116, 20, 0),
            ("column-reverse;justify-content:right", 96, 116, 20, 0),
        ] as [(String, Float, Float, Float, Float)]
    )
    func rtlColumnKeepsInlineAlignmentIndependentOfStacking(
        _ style: String,
        firstX: Float,
        secondX: Float,
        firstY: Float,
        secondY: Float
    ) throws {
        let tree = try flexItems("flex-direction:\(style)")
        let control = try flexItems("", direction: "ltr")
        let top = try #require(glyphPositions(in: control).first?.y)
        let points = glyphPositions(in: tree)
        try #require(points.count == 2)
        #expect(points[0].x.isApproximately(firstX, tolerance: 0.001))
        #expect(points[1].x.isApproximately(secondX, tolerance: 0.001))
        #expect((points[0].y - top).isApproximately(firstY, tolerance: 0.001))
        #expect((points[1].y - top).isApproximately(secondY, tolerance: 0.001))
    }

    @Test
    func nestedFlexItemsKeepInlineEmphasisAndApplyOpacityOnce() throws {
        let tree = try label(
            """
            <span style="display:inline-flex;flex-direction:column;width:40px">
              <span style="opacity:0.5">A<i>B</i></span><span>C</span>
            </span><span style="width:40px">D</span>
            """,
            style: "display:flex;align-items:center;justify-content:center;font-size:14px;line-height:20px"
        )
        let positions = glyphPositions(in: tree)
        try #require(positions.count == 4)
        #expect(positions[0].x.isApproximately(35, tolerance: 0.001))
        #expect(positions[3].x.isApproximately(75, tolerance: 0.001))
        #expect(positions[1].y.isApproximately(positions[0].y, tolerance: 0.001))
        #expect((positions[2].y - positions[0].y).isApproximately(20, tolerance: 0.001))
        #expect((positions[3].y - positions[0].y).isApproximately(10, tolerance: 0.001))
        let glyphs = runs(in: tree)
        #expect(glyphs.filter(\.attributes.isItalic).flatMap(\.glyphs).count == 1)
        #expect(glyphs.allSatisfy { $0.attributes.color.isOpaque })

        func opacities(_ layer: LayerTree.Layer) -> [Float] {
            layer.contents.flatMap { item -> [Float] in
                switch item {
                case .layer(let child): return opacities(child).map { $0 * layer.opacity }
                case .glyphs(let run): return Array(repeating: layer.opacity, count: run.glyphs.count)
                default: return []
                }
            }
        }
        let opacity = opacities(tree)
        try #require(opacity.count == 4)
        #expect(opacity[0].isApproximately(0.5, tolerance: 0.001))
        #expect(opacity[1].isApproximately(0.5, tolerance: 0.001))
        #expect(opacity[2].isApproximately(1, tolerance: 0.001))
        #expect(opacity[3].isApproximately(1, tolerance: 0.001))
    }

    @Test
    func diagramsNetUsesOnePixelCenteringBox() throws {
        let tree = try layer(
            """
            <g transform="translate(-0.5,-0.5)">
              <switch>
                <foreignObject style="overflow:visible;text-align:left" width="100%" height="100%">
                  <div xmlns="http://www.w3.org/1999/xhtml" style="display:flex;align-items:unsafe center;
                    justify-content:unsafe center;width:126px;height:1px;padding-top:48px;margin-left:9px">
                    <div style="box-sizing:border-box;font-size:0;text-align:center;color:#000">
                      <div style="display:inline-block;font-size:15px;font-family:Helvetica;
                        color:var(--ge-adaptive-fg,#000000);line-height:1.2;white-space:normal">
                        <b>Gateway</b><br/>port 80</div>
                    </div>
                  </div>
                </foreignObject>
                <text x="72" y="52">fallback</text>
              </switch>
            </g>
            """
        )
        let glyphs = runs(in: tree)
        #expect(glyphs.first?.attributes.weight == 700)
        #expect(glyphs.last?.attributes.weight == 400)
        #expect(glyphs.first?.attributes.color == .black)
        #expect(plainText(in: tree).isEmpty)
        let points = glyphPositions(in: tree)
        let first = try #require(points.first)
        let last = try #require(points.last)
        #expect((39...43).contains(first.x))
        #expect((41...45).contains(first.y))
        #expect((last.y - first.y).isApproximately(18, tolerance: 0.001))
        #expect(last.x > 85)
    }

    @Test
    func mermaidParagraphInheritsInlineStyleAndCentersWithinExplicitWidth() throws {
        let tree = try layer(
            """
            <style>
                .label { text-align: center }
                .label p { margin: 0 }
                .nodeLabel { color: #28253d }
            </style>
            <g class="label" transform="translate(7,10)">
                <foreignObject width="120" height="21">
                  <div xmlns="http://www.w3.org/1999/xhtml"
                    style="display:table;white-space:nowrap;line-height:1.5;font-size:14px;width:120px">
                    <span class="nodeLabel"><p>Read</p></span>
                  </div>
                </foreignObject>
            </g>
            """
        )
        let glyphs = runs(in: tree)
        #expect(glyphs.flatMap(\.glyphs).count == 4)
        #expect(glyphs.first?.attributes.color == LayerTree.Color(40, 37, 61))
        let first = try #require(glyphPositions(in: tree).first)
        #expect((49...52).contains(first.x))
        #expect((22...26).contains(first.y))
    }

    @Test
    func positionsRespectRelativePaddingMarginsAndInheritedFontSize() throws {
        let tree = try label("Hello", style: "font-size:20px;padding:0.5em 10%;margin:2px 5px", width: 100)
        let first = try #require(glyphPositions(in: tree).first)
        #expect(first.x.isApproximately(25, tolerance: 0.001))
        #expect((30...38).contains(first.y))
    }

    @Test(arguments: [("normal", 2), ("pre-line", 2), ("nowrap", 1), ("pre", 1)])
    func wrapsAtWordBoundaries(_ whiteSpace: String, lines: Int) throws {
        let tree = try label("Read Read", style: "white-space:\(whiteSpace);font-size:16px;line-height:20px", width: 43)
        let positions = glyphPositions(in: tree)
        let first = try #require(positions.first)
        let last = try #require(positions.last)
        #expect((last.y - first.y).isApproximately(Float((lines - 1) * 20), tolerance: 0.001))
    }

    @Test
    func unbreakableWordsOnlyEmergencyWrapOnRequest() throws {
        let ordinary = try label("abcdefghijk", style: "font-size:16px", width: 30)
        let breaking = try label("abcdefghijk", style: "font-size:16px;overflow-wrap:anywhere", width: 30)
        #expect(Set(glyphPositions(in: ordinary).map(\.y)).count == 1)
        #expect(Set(glyphPositions(in: breaking).map(\.y)).count >= 3)
    }

    @Test
    func collapsesSpacesAcrossRunsAndPreservesNonbreakingSpaces() throws {
        let tree = try label("  A \n <b>  B</b>   C&#160;&#160;D  ", style: "font-size:16px")
        #expect(runs(in: tree).flatMap(\.glyphs).count == 8)
    }

    @Test
    func inlinePaddingMovesTextAndFollowingRunsWithoutAddingGlyphs() throws {
        let basic = try label("HH", style: "font-size:14px")
        let padded = try label(
            "<span style='background:#fefce8;padding:3px 6px;margin:0 2px'>H</span>H",
            style: "font-size:14px"
        )
        let expected = glyphPositions(in: basic)
        let actual = glyphPositions(in: padded)
        try #require(expected.count == 2 && actual.count == 2)
        #expect((actual[0].x - expected[0].x).isApproximately(8, tolerance: 0.001))
        #expect((actual[1].x - expected[1].x).isApproximately(16, tolerance: 0.001))
        #expect(actual[0].y.isApproximately(expected[0].y, tolerance: 0.001))
    }

    @Test
    func subscriptAndSuperscriptShiftFromTheParentFontSize() throws {
        let tree = try label("H<sub>H</sub>H<sup>H</sup>", style: "font-size:15px;line-height:2")
        let actual = glyphPositions(in: tree)
        try #require(actual.count == 4)
        #expect((actual[1].y - actual[0].y).isApproximately(4, tolerance: 0.001))
        #expect((actual[3].y - actual[2].y).isApproximately(-6, tolerance: 0.001))
        #expect(actual[0].y.isApproximately(actual[2].y, tolerance: 0.001))
    }

    @Test
    func collapsedSpaceKeepsTheParentFontBeforeASmallerSpan() throws {
        let plain = try label("H H", style: "font-size:20px")
        let mixed = try label("H  <span style='font-size:10px'>H</span>", style: "font-size:20px")
        let expected = try #require(glyphPositions(in: plain).last)
        let actual = try #require(glyphPositions(in: mixed).last)
        #expect(actual.x.isApproximately(expected.x, tolerance: 0.001))
    }

    @Test
    func inlineBlockKeepsSurroundingTextOnOneBaseline() throws {
        let tree = try label(
            "H<span style='display:inline-block;font-size:12px;padding:0 4px'>H</span>H",
            style: "line-height:1.5"
        )
        let points = glyphPositions(in: tree)
        try #require(points.count == 3)
        #expect(points[1].x > points[0].x + 12)
        #expect(points[2].x > points[1].x + 10)
        #expect(points[0].y.isApproximately(points[1].y, tolerance: 0.001))
        #expect(points[0].y.isApproximately(points[2].y, tolerance: 0.001))
    }

    @Test
    func inlineBlockWrapsAsOneUnit() throws {
        let tree = try label(
            "ABC <span style='display:inline-block;width:40px;white-space:nowrap'>XY</span>",
            style: "font-size:16px;line-height:20px",
            width: 55
        )
        let points = glyphPositions(in: tree)
        try #require(points.count >= 5)
        let last = try #require(points.last)
        #expect((last.y - points[0].y).isApproximately(20, tolerance: 0.001))
        #expect(last.y.isApproximately(points[points.count - 2].y, tolerance: 0.001))
    }

    @Test
    func preformattedLineBreaksAndBlankLines() throws {
        let tree = try label("A\n\nB<br/>C", style: "white-space:pre;line-height:1.5;font-size:14px")
        let positions = glyphPositions(in: tree)
        try #require(positions.count == 3)
        #expect((positions[1].y - positions[0].y).isApproximately(42, tolerance: 0.001))
        #expect((positions[2].y - positions[1].y).isApproximately(21, tolerance: 0.001))
    }

    @Test
    func nestedStylesAndVisibility() throws {
        let tree = try label(
            """
            <span style="visibility:hidden">skip</span><b style="color:blue">A<i>B</i></b>
            """,
            style: "color:red"
        )
        let glyphs = runs(in: tree)
        let visible = glyphs.filter { $0.attributes.weight == 700 }
        #expect(visible.allSatisfy { $0.attributes.color == LayerTree.Color(0, 0, 255) })
        #expect(visible.last?.attributes.isItalic == true)
        #expect(visible.flatMap(\.glyphs).count == 2)
        #expect(glyphs.flatMap(\.glyphs).count <= 3)
    }

    @Test
    func bidiRightToLeftAndCJKFallback() throws {
        let tree = try label("שלום", style: "direction:rtl;font-size:16px")
        let positions = glyphPositions(in: tree)
        let left = try #require(positions.map(\.x).min())
        #expect(left > 85)
        let cjk = try label("漢字かな", style: "font-size:18px")
        let glyphs = runs(in: cjk).flatMap(\.glyphs)
        #expect(glyphs.count == 4)
        #expect(!glyphs.contains(0))
    }

    @Test
    func colorEmojiSurviveBetweenTextRuns() throws {
        let tree = try label("A😀B", style: "font-size:16px")
        #expect(countImages(in: tree) >= 1)
        #expect(runs(in: tree).flatMap(\.glyphs).count == 2)
    }

    @Test(arguments: [
        "<bdo dir='rtl'>abc</bdo>",
        "<span style='unicode-bidi:bidi-override;direction:rtl'>abc</span>",
    ])
    func inlineDirectionOverrideDoesNotLeakToAdjacentText(_ content: String) throws {
        let reversed = try label("X\(content)Y", style: "font-size:16px")
        let expected = try label("XcbaY", style: "font-size:16px")
        #expect(runs(in: reversed).flatMap(\.glyphs) == runs(in: expected).flatMap(\.glyphs))
    }

    @Test(arguments: ["display='none' width='100'", "width='0'", "width='100' opacity='0'"])
    func selectingHiddenOrZeroSizeSupportedContentSuppressesFallback(_ attributes: String) throws {
        let tree = try layer(
            """
            <switch>
              <foreignObject \(attributes) height="40">
                <div xmlns="http://www.w3.org/1999/xhtml">first</div>
              </foreignObject>
              <text x="0" y="10">fallback</text>
            </switch>
            """
        )
        #expect(plainText(in: tree).isEmpty)
    }

    @Test(arguments: ["", "overflow='hidden'", "style='overflow:clip'"])
    func clipsEmbeddingViewportAndNestedContentUnlessVisible(_ overflow: String) throws {
        func clips(in layer: LayerTree.Layer) -> [LayerTree.Rect] {
            var results = layer.clip.compactMap { $0.shape.bounds }
            for item in layer.contents {
                if case .layer(let child) = item { results += clips(in: child) }
            }
            return results
        }
        let tree = try layer(
            """
            <foreignObject width="80" height="50" \(overflow)>
              <div xmlns="http://www.w3.org/1999/xhtml" style="width:55px;height:20px;overflow:clip">
                <span style="white-space:nowrap">Clip the long label</span>
              </div>
            </foreignObject>
            """
        )
        let regions = clips(in: tree)
        #expect(regions.contains(LayerTree.Rect(x: 0, y: 0, width: 80, height: 50)))
        #expect(regions.contains(LayerTree.Rect(x: 0, y: 0, width: 55, height: 20)))
        let visible = try layer(
            """
            <foreignObject width="80" height="50" overflow="visible">
              <div xmlns="http://www.w3.org/1999/xhtml" style="overflow:visible">No clip</div>
            </foreignObject>
            """
        )
        #expect(clips(in: visible).isEmpty)
    }

    @Test(
        arguments: [
            ("", 34),
            ("padding:6px", 34),
            ("display:flex;flex-direction:column", 48),
        ] as [(String, Float)]
    )
    func collapsesAdjacentParagraphMarginsOnlyInBlockFlow(_ css: String, step: Float) throws {
        let tree = try label("<p>A</p><p>B</p>", style: "font-size:14px;line-height:20px;\(css)")
        let positions = glyphPositions(in: tree)
        try #require(positions.count == 2)
        #expect((positions[1].y - positions[0].y).isApproximately(step, tolerance: 0.001))
    }

    @Test
    func directionalStartAndEndAlignmentsMirror() throws {
        let left = try label("Read", style: "direction:ltr;text-align:start")
        let right = try label("Read", style: "direction:rtl;text-align:start")
        let end = try label("Read", style: "direction:rtl;text-align:end")
        let leftX = try #require(glyphPositions(in: left).first?.x)
        let rightX = try #require(glyphPositions(in: right).first?.x)
        let endX = try #require(glyphPositions(in: end).first?.x)
        #expect(leftX.isApproximately(10, tolerance: 0.001))
        #expect(endX.isApproximately(leftX, tolerance: 0.001))
        #expect(rightX > 90)
    }

    @Test
    func deepestSupportedBlockTreePreservesText() throws {
        let nested = String(repeating: "<div>", count: 31) + "Read" + String(repeating: "</div>", count: 31)
        let tree = try label(nested, style: "font-size:16px")
        #expect(runs(in: tree).flatMap(\.glyphs).count == 4)
    }

    @Test
    func deepestInlineBlockTreeRetainsEveryLabel() throws {
        let nested =
            String(repeating: "A<span style='display:inline-block'>", count: 31)
            + "B" + String(repeating: "</span>", count: 31)
        let tree = try label(nested, style: "font-size:12px", width: 400)
        #expect(runs(in: tree).flatMap(\.glyphs).count == 32)
    }

    @Test
    func inlineAndBlockChildrenReturnToTheirOwnParentInPaintOrder() throws {
        let tree = try label(
            """
            A<span style="display:inline-block;width:36px">B<span style="display:inline-block">C</span>D</span>E\
            <div>F</div>G<span style="display:inline-block;width:46px">H</span>I
            """,
            style: "font-size:12px;line-height:20px",
            width: 160
        )
        let reference = try label("ABCDEFGHI", style: "font-size:12px;line-height:20px")
        let glyphs = runs(in: tree).flatMap(\.glyphs)
        #expect(glyphs == runs(in: reference).flatMap(\.glyphs))
        let points = glyphPositions(in: tree)
        try #require(points.count == 9)
        #expect((points[4].x - points[1].x).isApproximately(36, tolerance: 0.001))
        #expect((points[8].x - points[7].x).isApproximately(46, tolerance: 0.001))
        #expect((points[5].y - points[0].y).isApproximately(20, tolerance: 0.001))
        #expect((points[6].y - points[0].y).isApproximately(40, tolerance: 0.001))
    }

    // Keep parsing, layout and destruction on the worker. In a Debug
    // build, recursively typesetting 31 attachments exhausted this stack.
    @Test(arguments: ["inline-block", "inline-flex", "inline", "block"])
    func supportedLabelDepthFitsAWorkerStack(_ display: String) throws {
        let nested =
            String(repeating: "A<span style='display:\(display)'>", count: 31)
            + "B" + String(repeating: "</span>", count: 31)
        let xml = """
            <svg width="540" height="800" font-family="Helvetica">
              <foreignObject width="540" height="800">
                <div xmlns="http://www.w3.org/1999/xhtml" style="font-size:12px">\(nested)</div>
              </foreignObject>
            </svg>
            """
        #expect(try workerGlyphCount(xml) == 32)
    }

    @Test(arguments: ["inline", "inline-block", "inline-flex", "block"])
    func referencedLabelWithinNestedSwitchesFitsAWorkerStack(_ display: String) throws {
        let nested =
            String(repeating: "A<span style='display:\(display)'>", count: 31) + "B"
            + String(repeating: "</span>", count: 31)
        // One switch in each target reaches both independent expansion
        // ceilings without exceeding the XML parser's nesting limit.
        let uses = (1...15).map {
            "<g id='u\($0)'><switch><use href='#u\($0 - 1)'/></switch></g>"
        }.joined()
        let xml = """
            <svg width="540" height="800" font-family="Helvetica">
              <defs>
                <g id="u0">
                  <switch>
                  <foreignObject width="540" height="800">
                    <div xmlns="http://www.w3.org/1999/xhtml" style="font-size:12px">\(nested)</div>
                  </foreignObject>
                  </switch>
                </g>
                \(uses)
              </defs>
              <use href="#u15"/>
            </svg>
            """
        #expect(try workerGlyphCount(xml) == 32)
    }

    @Test(arguments: [0, 14, 15, 31])
    func deepestMarkerLabelFitsAWorkerStack(_ tspanDepth: Int) throws {
        var leaf: String
        if tspanDepth > 0 {
            // Root SVG and switch leave 14 slots of the XML recursive depth
            // allowance for tspan. XHTML spans use the separate label limit.
            let text =
                String(repeating: "AA<tspan>", count: tspanDepth) + "BBBB"
                + String(repeating: "</tspan>", count: tspanDepth)
            leaf = "<text y='18' letter-spacing='1'>\(text)</text>"
        } else {
            let spans =
                String(repeating: "A<span style='display:inline-block'>", count: 31) + "B"
                + String(repeating: "</span>", count: 31)
            leaf = """
                <foreignObject width="540" height="800">
                  <div xmlns="http://www.w3.org/1999/xhtml" style="font-size:12px">\(spans)</div>
                </foreignObject>
                """
        }
        var markers = ""
        for index in 0..<16 {
            markers += """
                <marker id="m\(index)" markerWidth="540" markerHeight="800">
                  <switch>\(leaf)</switch>
                </marker>
                """
            leaf = "<path d='M0 0L1 1' marker-end='url(#m\(index))'/>"
        }
        let xml = """
            <svg width="600" height="900" font-family="Helvetica">
              <defs>\(markers)</defs>\(leaf)
            </svg>
            """
        if tspanDepth > 14 {
            #expect(throws: SVG.LimitError(resource: .recursiveDepth, limit: 16)) {
                try workerGlyphCount(xml)
            }
        } else {
            #expect(try workerGlyphCount(xml) == 32)
        }
    }

    private func workerGlyphCount(_ xml: String) throws -> Int {
        let outcome = Mutex<Result<Int, any Swift.Error>?>(nil)
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            let result = Result {
                let drawing = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
                guard drawing.hasDrawingCommands else { return 0 }
                let svg = try DOM.SVG.parse(xml: xml)
                var pending = [LayerTree.Builder(svg: svg).makeLayer()]
                var count = 0
                while let layer = pending.popLast() {
                    for item in layer.contents {
                        switch item {
                        case .layer(let child): pending.append(child)
                        case .glyphs(let run): count += run.glyphs.count
                        default: break
                        }
                    }
                }
                return count
            }
            outcome.withLock { $0 = result }
            done.signal()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        try #require(done.wait(timeout: .now() + 30) == .success)
        let result = try #require(outcome.withLock { $0 })
        return try result.get()
    }

    @Test
    func adjacentAttachmentsKeepTheirOwnWidths() throws {
        let tree = try label(
            """
            A<span style="display:inline-block;width:29px">B</span>\
            <span style="display:inline-block;width:41px">C</span>D
            """,
            style: "font-size:12px"
        )
        let reference = try label("ABCD", style: "font-size:12px")
        #expect(runs(in: tree).flatMap(\.glyphs) == runs(in: reference).flatMap(\.glyphs))
        let points = glyphPositions(in: tree)
        try #require(points.count == 4)
        #expect((points[2].x - points[1].x).isApproximately(29, tolerance: 0.001))
        #expect((points[3].x - points[2].x).isApproximately(41, tolerance: 0.001))
    }

    @Test
    func anOversizeFirstParagraphStopsBeforeLaterSiblingsSpendTheLayerBudget() throws {
        let lines = String(repeating: "A\n", count: 4097)
        let later = String(repeating: "<div>later</div>", count: 32)
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="120" height="60">
                  <switch>
                    <foreignObject width="100" height="60">
                      <div xmlns="http://www.w3.org/1999/xhtml" style="white-space:pre">\(lines)\(later)</div>
                    </foreignObject>
                    <text x="0" y="10">fallback</text>
                  </switch>
                </svg>
                """
        )
        var limits = SVG.Limits()
        limits.maxLayers = 24
        let tree = try SVGExecution.run(limits: limits) {
            LayerTree.Builder(svg: svg).makeLayer()
        }
        #expect(plainText(in: tree) == "fallback")
        #expect(runs(in: tree).isEmpty)
    }

    @Test
    func excessiveLineCountDiscardsTheEntireBranch() throws {
        let manyLines = String(repeating: "A\n", count: 4097)
        let tree = try layer(
            """
            <switch>
              <foreignObject width="100" height="80">
                <div xmlns="http://www.w3.org/1999/xhtml" style="white-space:pre">\(manyLines)</div>
              </foreignObject>
              <text x="0" y="10">fallback</text>
            </switch>
            """
        )
        #expect(plainText(in: tree) == "fallback")
        #expect(runs(in: tree).isEmpty)
    }

    @Test
    func checkedLayoutSurfacesBudgetExhaustion() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="120" height="60">
                    <foreignObject width="120" height="60">
                        <div xmlns="http://www.w3.org/1999/xhtml">A costly label</div>
                    </foreignObject>
                </svg>
                """
        )
        var limits = SVG.Limits()
        limits.maxWork = 1
        #expect(throws: SVG.LimitError(resource: .work, limit: 1)) {
            try SVGExecution.run(limits: limits) {
                LayerTree.Builder(svg: svg).makeLayer()
            }
        }
    }

    @Test(arguments: ["2000000", "-2000000", "100000em"])
    func excessiveInheritedSpacingUsesFallback(_ spacing: String) throws {
        let tree = try layer(
            """
            <switch>
              <foreignObject width="100" height="40" letter-spacing="\(spacing)">
                <div xmlns="http://www.w3.org/1999/xhtml">first</div>
              </foreignObject>
              <text x="20" y="30">fallback</text>
            </switch>
            """
        )
        #expect(plainText(in: tree) == "fallback")
        #expect(runs(in: tree).isEmpty)
    }
    #endif

    @Test(arguments: ["requiredExtensions='unknown'", "systemLanguage='zz-ZZ'"])
    func failingConditionsChooseTheNextBranch(_ condition: String) throws {
        let tree = try layer(
            """
            <switch>
              <foreignObject width="100" height="40" \(condition)>
                <div xmlns="http://www.w3.org/1999/xhtml">first</div>
              </foreignObject>
              <text x="20" y="30">fallback</text>
            </switch>
            """
        )
        #expect(plainText(in: tree) == "fallback")
        #expect(runs(in: tree).isEmpty)
    }

    @Test
    func unsupportedContentNeverLeavesAPartialLabel() throws {
        let tree = try layer(
            """
            <foreignObject width="100" height="40">
                <div xmlns="http://www.w3.org/1999/xhtml">partial<img src="ignored"/>discarded</div>
            </foreignObject>
            """
        )
        #expect(plainText(in: tree).isEmpty)
        #expect(runs(in: tree).isEmpty)
    }

    @Test
    func unsupportedContentUsesFallback() throws {
        let tree = try layer(
            """
            <switch>
              <foreignObject width="100" height="40">
                <video xmlns="http://www.w3.org/1999/xhtml">unsupported</video>
              </foreignObject>
              <text x="20" y="30">fallback</text>
            </switch>
            """
        )
        #expect(plainText(in: tree) == "fallback")
        #expect(runs(in: tree).isEmpty)
    }
}
