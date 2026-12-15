// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
@testable import SwiftDraw
import SwiftDrawDOM
import Testing

struct NativeLineHeightTests {
    private func height(_ face: CTFont, embedded: Bool = false) -> CGFloat {
        var a = CTFontGetAscent(face)
        let d = CTFontGetDescent(face)
        if !embedded, ["Helvetica", "Times", "Courier"].contains(CTFontCopyFamilyName(face) as String) {
            a += ((a + d) * 0.15).rounded()
        }
        return a.rounded() + d.rounded() + CTFontGetLeading(face).rounded()
    }

    private func normal(_ name: String, size: Float, weight: Int = 400, italic: Bool = false) -> CGFloat {
        let selected = CGProvider.createFont(for: [.name(name)], size: size, weight: weight, isItalic: italic)
        return height(selected.font)
    }

    private func boxes(_ image: SVG) -> [CGRect] {
        image.commands.compactMap { command in
            if case .fill(let path, _) = command { return path.boundingBoxOfPath }
            return nil
        }
    }

    @Test(arguments: ["Arial", "Helvetica", "Times", "Courier", "PingFang SC", "Apple Color Emoji"])
    func normalUsesTheRequestedSizeAndFirstAvailableFamily(_ family: String) throws {
        let image = try SVG(
            parsingXML: """
                <svg width="2rlh" height="1lh" style="font: italic 700 32px 'Missing Family XYZ', '\(family)'">
                  <rect width="1lh" height="1rlh" font-size="63"/>
                </svg>
                """,
            limits: .untrusted
        )
        let root = normal(family, size: 32, weight: 700, italic: true)
        let child = normal(family, size: 63, weight: 700, italic: true)
        #expect(image.size == CGSize(width: 2 * root, height: root))
        #expect(boxes(image) == [CGRect(x: 0, y: 0, width: child, height: root)])
    }

    @Test
    func normalRecomputesWhileAParentLengthStaysFixed() throws {
        let image = try SVG(
            parsingXML: """
                <svg width="400" height="200" font-family="Times" font-size="16">
                  <style>.child { font-family: Arial !important; font-size: 31px }</style>
                  <g font-family="Courier" font-size="27">
                    <rect class="child" style="font-family: Times" width="1lh" height="1rlh"/>
                    <rect class="child" style="line-height: 1lh" width="1lh" height="1rlh"/>
                    <rect style="line-height: 1rlh" width="1lh" height="1rlh"/>
                    <path d="M5 10H150" stroke="red" stroke-width=".5lh" fill="none"/>
                  </g>
                </svg>
                """,
            limits: .untrusted
        )
        let root = normal("Times", size: 16)
        let parent = normal("Courier", size: 27)
        let first = normal("Arial", size: 31)
        #expect(boxes(image).map(\.width) == [first, parent, root])
        #expect(boxes(image).map(\.height) == [root, root, root])
        let strokes = image.commands.compactMap { command -> CGFloat? in
            if case .setLine(let value) = command { return value }
            return nil
        }
        #expect(strokes == [parent / 2])
    }

    @Test(arguments: ["1lh", "1rlh"])
    func rootLineHeightUsesInitialMetrics(_ unit: String) throws {
        let image = try SVG(
            parsingXML: """
                <svg width="1lh" height="1rlh" style="font: 56px/\(unit) Courier"/>
                """,
            limits: .untrusted
        )
        let initial = normal("Times", size: 16)
        #expect(image.size == CGSize(width: initial, height: initial))
    }

    @Test(arguments: ["horizontal-tb", "vertical-rl", "vertical-lr"])
    func lineHeightUsesHorizontalMetricsEvenWhenTheGlyphsAreVertical(_ mode: String) throws {
        let image = try SVG(
            parsingXML: """
                <svg width="100" height="100" font-family="Helvetica" font-size="31" writing-mode="\(mode)">
                  <rect x="1lh" y="1rlh" width="1lh" height="1lh" text-orientation="upright"/>
                  <rect x="1lh" y="1rlh" width="1lh" height="1lh" text-orientation="sideways"/>
                </svg>
                """,
            limits: .untrusted
        )
        let h = normal("Helvetica", size: 31)
        #expect(boxes(image) == Array(repeating: CGRect(x: h, y: h, width: h, height: h), count: 2))
    }

    private func fixture() throws -> (Data, String) {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
        return (
            data,
            """
            <style>@font-face { font-family: Helvetica; src: url(data:font/ttf;base64,\(data.base64EncodedString())) }</style>
            """
        )
    }

    @Test
    func privateFaceIsDecodedOnceAcrossIntrinsicSizeGeometryStrokeAndText() throws {
        let (data, css) = try fixture()
        let font = CGProvider.createFont(for: [.truetype(data)], size: 31).font
        let h = height(font, embedded: true)
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = data.count
        let xml = """
            <svg width="5lh" height="2rlh" font-size="31" font-family="Missing XYZ, Helvetica">
              \(css)
              <rect x="1lh" width="1rlh" height="1lh"/>
              <path d="M10 20H50" fill="none" stroke="red" stroke-width=".25lh"/>
              <text x="4" y="30">ABC</text>
            </svg>
            """
        let image = try SVG(parsingXML: xml, limits: limits)
        #expect(image.size == CGSize(width: 5 * h, height: 2 * h))
        #expect(boxes(image).first == CGRect(x: h, y: 0, width: h, height: h))
        #expect(
            image.commands.contains {
                if case .setLine(let w) = $0 { return w == h / 4 }; return false
            }
        )
        limits.maxFontBytes = data.count - 1
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: data.count - 1)) {
            _ = try SVG(parsingXML: xml, limits: limits)
        }
    }

    @Test
    func repeatedNormalMeasurementStillHitsAfterManyOtherStyles() throws {
        let provider = LayerTree.Builder.DocumentFonts(styles: [])
        for size in 1...257 {
            _ = try #require(provider.normalLineHeight(for: DOM.FontMetrics(size: Float(size))))
        }
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1024
        try SVGExecution.run(limits: limits) {
            for _ in 0..<16 {
                _ = try #require(provider.normalLineHeight(for: DOM.FontMetrics(size: 257)))
            }
        }
    }

    @Test
    func onlyTheFirstAvailableSourceIsNeededForMetrics() throws {
        let (bytes, _) = try fixture()
        let css = """
            @font-face {font-family: Box; src: url(data:font/ttf;base64,\(bytes.base64EncodedString()))}
            @font-face {font-family: Box; src: local('Missing Name XX'), local('Courier')}
            """
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        let image = try SVG(
            parsingXML: """
                <svg width="1lh" height="1rlh" style="font: 43px Box"><style>\(css)</style></svg>
                """,
            limits: limits
        )
        let expected = normal("Courier", size: 43)
        #expect(image.size == CGSize(width: expected, height: expected))
    }

    @Test
    func labelAndGeometryUseTheFaceThatActuallyLoaded() throws {
        let bad = Data([0, 1, 2])
        let attributes = LayerTree.TextAttributes(
            color: .black,
            font: [.truetype(bad), .name("Helvetica")],
            size: 40,
            anchor: .start,
            baseline: .auto
        )
        let label = LayerTree.Builder.LabelLayout.Font(attributes: attributes)
        let image = try SVG(
            parsingXML: """
                <svg width="1lh" height="1rlh" style="font: 40px Rejected, Helvetica">
                  <style>@font-face {font-family: Rejected; src: url(data:font/ttf;base64,AAEC)}</style>
                </svg>
                """,
            limits: .untrusted
        )
        let expected = normal("Helvetica", size: 40)
        #expect(image.size.width == expected)
        #expect(CGFloat(label.normalHeight) == expected)
    }

    @Test
    func geometrySkipsFacesWhichExcludeSpaceAndNamedInstalledFamiliesUnderneathThem() throws {
        let (data, _) = try fixture()
        let absolute = "url(data:font/ttf;base64,\(data.base64EncodedString()))"
        let xml = """
            <svg width="1lh" height="1rlh" style="font: 40px Helvetica, 'Apple Color Emoji'">
              <style>
                @font-face {font-family: Helvetica; src: \(absolute); unicode-range: U+0300-03FF}
              </style>
            </svg>
            """
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        let image = try SVG(parsingXML: xml, limits: limits)
        let expected = normal("Apple Color Emoji", size: 40)
        #expect(image.size.width == expected)
        #expect(image.size.height == expected)
    }

    @Test
    func laterRuleOnlyReplacesItsPartOfTheCompositeFace() throws {
        let (data, _) = try fixture()
        let xml = """
            <svg width="1lh" height="1rlh" style="font: 40px Box">
              <style>
                @font-face {font-family: Box; src: local('Courier'); unicode-range: U+0-3F}
                @font-face {font-family: Box; src: url(data:font/ttf;base64,\(data.base64EncodedString()));
                  unicode-range: U+0030-39, U+0041-5a}
              </style>
            </svg>
            """
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        let image = try SVG(parsingXML: xml, limits: limits)
        #expect(image.size.width == normal("Courier", size: 40))
    }

    @Test
    func geometryOnlyFontResolutionIsLazyAndBudgeted() throws {
        let (_, css) = try fixture()
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        func draw(_ attributes: String, body: String = "") throws -> SVG {
            try SVG(parsingXML: "<svg \(attributes)>\(css)\(body)</svg>", limits: limits)
        }
        let style = #"font-size="31" font-family="Helvetica""#
        _ = try draw(#"width="80" height="60" \#(style)"#)
        _ = try draw(#"width="1lh" height="1rlh" \#(style) style="line-height: 1.5""#)
        _ = try draw(#"width="80" height="60" \#(style)"#, body: #"<rect x="0lh" y="0rlh" width="6" height="8"/>"#)
        _ = try draw(#"width="80" height="60" \#(style)"#, body: #"<rect x="1lh" font-size="0" width="6" height="8"/>"#)
        let first = try draw(#"width="1lh" height="1rlh" font-family="Times, Helvetica" font-size="31""#)
        #expect(first.size.width == normal("Times", size: 31))
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 0)) {
            _ = try draw(#"width="1lh" height="1rlh" \#(style)"#)
        }
    }
}
#endif
