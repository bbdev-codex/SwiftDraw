// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeUnicodeRangeRenderingTests {
    private typealias Builder = LayerTree.Builder

    private func resource(_ name: String = "Silkscreen-Regular.ttf") throws -> Data {
        try Data(contentsOf: Bundle.test.url(forResource: name))
    }

    private func source(_ data: Data) -> String {
        "url(data:font/ttf;base64,\(data.base64EncodedString()))"
    }

    private func layout(
        _ css: String,
        family: String = "Signal, Helvetica",
        body: String = "<text>ABCA</text>"
    ) throws -> (Builder, DOM.Text, Builder.State) {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="480" height="90"
                     font-size="32" font-family="\(family)">
                  <style>\(css)</style>
                  \(body)
                </svg>
                """
        )
        let text = try #require(svg.childElements.compactMap { $0 as? DOM.Text }.first)
        let builder = Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        return (builder, text, builder.createState(for: text, inheriting: root))
    }

    private func faces(_ runs: [Builder.ShapedRun]) -> [String] {
        runs.flatMap { run in run.glyphs.map { _ in run.fontName } }
    }

    private func overlapping(_ data: Data, privateLast: Bool = false) -> String {
        let subset = "@font-face {font-family: Signal; src: \(source(data)); unicode-range: U+41-42}"
        let override = "@font-face {font-family: sIGnaL; src: local('Courier'); unicode-range: U+42}"
        return privateLast ? "\(override)\n\(subset)" : "\(subset)\n\(override)"
    }

    @Test(arguments: [false, true])
    func theLastMatchingFaceWinsOnlyInsideItsOwnRange(_ privateLast: Bool) throws {
        let (builder, _, state) = try layout(overlapping(resource(), privateLast: privateLast))
        let attributes = builder.makeTextAttributes(with: state)
        let runs = Builder.makeShapedText("ABCA", with: attributes)
        let glyphs = runs.flatMap(\.glyphs)
        #expect(faces(runs) == ["Silkscreen", privateLast ? "Silkscreen" : "Courier", "Helvetica", "Silkscreen"])
        #expect(glyphs.map(\.index) == [0, 1, 2, 3])
        #expect(glyphs.allSatisfy { $0.glyph != 0 && $0.advance > 0 })
    }

    @Test
    func theLineAndItsOutlinesUseTheSameFacesAsTheIndividualLetters() throws {
        let data = try resource()
        let (builder, _, state) = try layout(overlapping(data))
        let attributes = builder.makeTextAttributes(with: state)
        let expected: [LayerTree.TextAttributes.Font] = [
            .truetype(data), .name("Courier"), .name("Helvetica"), .truetype(data),
        ]
        let provider = CGProvider()
        var total: LayerTree.Float = 0
        for (letter, font) in zip("ABCA", expected) {
            var reference = attributes
            reference.font = [font]
            let text = String(letter)
            let path = try #require(provider.createPath(from: text, at: .zero, with: reference))
            #expect(!path.isEmpty)
            #expect(provider.createPath(from: text, at: .zero, with: attributes) == path)
            total += Builder.makeAdvance(for: text, with: reference)
        }
        // No adjacent letters use the same face, so no pair can kern across the boundary.
        let measured = Builder.makeAdvance(for: "ABCA", with: attributes)
        #expect(measured.isApproximately(total, tolerance: 0.001))
    }

    @Test
    func missingGlyphsContinueThroughTheCompositeAndThenTheNextFamily() throws {
        let (builder, _, state) = try layout(
            """
            @font-face {font-family: Signal; src: local('Helvetica'); unicode-range: U+03A9}
            @font-face {font-family: Signal; src: \(source(resource())); unicode-range: U+41,U+03A9}
            """,
            family: "Signal, Courier"
        )
        // Silkscreen allows omega here but its cmap lacks it. C exists in both faces and is excluded from both.
        let runs = Builder.makeShapedText("AΩCA", with: builder.makeTextAttributes(with: state))
        #expect(faces(runs) == ["Silkscreen", "Helvetica", "Courier", "Silkscreen"])
        #expect(runs.flatMap(\.glyphs).allSatisfy { $0.glyph != 0 })
    }

    @Test
    func twoAliasesOfTheSameBytesDoNotShareTheFirstRestriction() throws {
        let url = source(try resource())
        let (builder, _, state) = try layout(
            """
            @font-face {font-family: First; src: \(url); unicode-range: U+41}
            @font-face {font-family: Third; src: \(url); unicode-range: U+43}
            """,
            family: "First, Third, Courier"
        )
        let runs = Builder.makeShapedText("ABCA", with: builder.makeTextAttributes(with: state))
        #expect(faces(runs) == ["Silkscreen", "Courier", "Silkscreen", "Silkscreen"])
    }

    @Test(arguments: [false, true])
    func aPaintedIsolateKeepsItsGlyphsAndRotationsInAnRTLParagraph(_ onPath: Bool) throws {
        let (builder, text, state) = try layout(
            overlapping(resource()),
            body: """
                <text direction="rtl" x="420" rotate="1 2 3 4 5 6">א<tspan direction="ltr"
                  unicode-bidi="isolate">A<tspan lang="en" fill="red">B</tspan>CA</tspan>ב</text>
                """
        )
        let runs = builder.makeTextChunks(for: text, with: state, onPath: onPath).flatMap(\.runs)
        try #require(runs.map(\.string) == ["ב", "A", "B", "C", "A", "א"])
        #expect(runs.map(\.rotate) == [6, 2, 3, 4, 5, 1])
        #expect(runs[2].state.language == "en")
        let latin = runs[1...4].flatMap { $0.glyphs ?? [] }
        #expect(latin.map(\.fontName) == ["Silkscreen", "Courier", "Helvetica", "Silkscreen"])
        #expect(latin.allSatisfy { $0.glyph != 0 })
    }

    @Test
    func aCombiningSequenceAndSupplementaryCharacterKeepTheirUTF16Positions() throws {
        let (builder, _, state) = try layout(
            "@font-face {font-family: Signal; src: \(source(resource())); unicode-range: U+65}"
        )
        let text = "e\u{0301}🌏e"
        let runs = Builder.makeShapedText(text, with: builder.makeTextAttributes(with: state))
        let clusters = Builder.makeShapedCharacters(runs, for: text)
        try #require(clusters.count == 3)
        // The first cluster needs an acute. Neither that mark nor U+00E9 is in the private range.
        #expect(!clusters[0].glyphs.isEmpty)
        #expect(clusters[0].glyphs.allSatisfy { $0.fontName == "Helvetica" && $0.glyph != 0 })
        #expect(clusters[1].usesColorFont)
        #expect(clusters[2].glyphs.map(\.fontName) == ["Silkscreen"])
        #expect(runs.flatMap(\.glyphs).last?.index == 4)
    }

    @Test
    func aLigatureAcrossTwoRangesOfOneFaceSurvives() throws {
        let data = try resource("Roboto-Regular.ttf")
        let (builder, _, state) = try layout(
            "@font-face {font-family: Signal; src: \(source(data)); unicode-range: U+66,U+69}"
        )
        let attributes = builder.makeTextAttributes(with: state)
        var reference = attributes
        reference.font = [.truetype(data)]
        let expected = Builder.makeShapedText("ffi", with: reference).flatMap(\.glyphs)
        try #require(expected.count > 0 && expected.count < 3)
        let actual = Builder.makeShapedText("ffi", with: attributes)
        #expect(actual.flatMap(\.glyphs) == expected)
        #expect(actual.allSatisfy { $0.fontName == "RobotoRegular" })
    }

    @Test
    func aPrecomposedAliasCanSupplyAnEntireCombiningSequence() throws {
        let data = try resource("Roboto-Regular.ttf")
        let (builder, _, state) = try layout(
            "@font-face {font-family: Signal; src: \(source(data)); unicode-range: U+E9}"
        )
        let attributes = builder.makeTextAttributes(with: state)
        let runs = Builder.makeShapedText("ee\u{0301}ée", with: attributes)
        let glyphs = runs.flatMap(\.glyphs)
        try #require(faces(runs) == ["Helvetica", "RobotoRegular", "RobotoRegular", "Helvetica"])
        #expect(glyphs.map(\.index) == [0, 1, 3, 4])
        #expect(glyphs[1].glyph == glyphs[2].glyph)
        #expect(glyphs[1].glyph != 0)
    }

    @Test
    func synthesisIsSelectedByFaceEvenWhenTheLocalNameMatches() throws {
        let (builder, _, state) = try layout(
            """
            @font-face {font-family: Light; font-weight: 400; src: local(Courier); unicode-range: U+0041}
            @font-face {font-family: Heavy; font-weight: 700; src: local(Courier); unicode-range: U+0042}
            """,
            family: "Light, Heavy",
            body: #"<text font-weight="700">ABBA</text>"#
        )
        let attributes = builder.makeTextAttributes(with: state)
        let shaped = Builder.makeShapedText("ABBA", with: attributes)
        try #require(faces(shaped) == Array(repeating: "Courier", count: 4))
        #expect(shaped.map(\.fontSlot) == [0, 1, 0])
        let glyphs = shaped.flatMap(\.glyphs)
        #expect((glyphs[0].advance - glyphs[1].advance).isApproximately(32 / 36, tolerance: 0.001))
        var plain = attributes
        plain.font = [.postScript("Courier")]
        let expected = Builder.makeAdvance(for: "ABBA", with: plain) + 2 * 32 / 36
        #expect(Builder.makeAdvance(for: "ABBA", with: attributes).isApproximately(expected, tolerance: 0.001))
        #expect(glyphs.map(\.advance).reduce(0, +).isApproximately(expected, tolerance: 0.001))
    }

    @Test
    func matchingChargesForNewSpansAndReusesContiguousSelections() throws {
        let (builder, _, state) = try layout(overlapping(resource()))
        let font = CGProvider.createFont(for: builder.makeTextAttributes(with: state))
        let subsets = try #require(font.subsets)
        let single = NSAttributedString(string: String(repeating: "A", count: 1024))
        let alternating = NSAttributedString(string: String(repeating: "AB", count: 512))
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4096
        let span = try SVGExecution.run(limits: limits) { subsets.select(in: single) }
        #expect(span.string == single.string)
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            try SVGExecution.run(limits: limits) { subsets.select(in: alternating) }
        }
    }

    @Test
    func aLongListOfExcludedFacesCostsWorkEvenWithoutAnyInk() throws {
        let (builder, _, state) = try layout(
            String(repeating: "@font-face{font-family:Signal; src:local(Courier); unicode-range:U+41}\n", count: 24)
        )
        let font = CGProvider.createFont(for: builder.makeTextAttributes(with: state))
        let subsets = try #require(font.subsets)
        let text = NSAttributedString(string: "bcdefghijklmnopqrstuvwxyz")
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4096
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            try SVGExecution.run(limits: limits) { subsets.select(in: text) }
        }
    }

    #if canImport(ImageIO)
    @Test(arguments: [false, true])
    func aComposedSpellingDoesNotReplaceAnotherLabelFamily(_ reverse: Bool) throws {
        let names = ["Café", "Cafe\u{0301}"]
        let css = """
            @font-face {font-family: '\(names[0])'; src: local('Courier'); unicode-range: U+41}
            @font-face {font-family: '\(names[1])'; src: local('Helvetica'); unicode-range: U+41}
            """
        let order = reverse ? [1, 0] : [0, 1]
        let runs = try labels(
            css,
            text: order.map {
                "<span style=\"font-family:'\(names[$0])'\">A</span>"
            }.joined()
        )
        let expected = ["Courier", "Helvetica"]
        #expect(runs.flatMap { run in run.glyphs.map { _ in run.fontName } } == order.map { expected[$0] })
    }

    private func labels(_ css: String, text: String) throws -> [LayerTree.GlyphRun] {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="320" height="96" font-family="Signal, Helvetica">
                  <style>\(css)</style>
                  <foreignObject width="320" height="96">
                    <div xmlns="http://www.w3.org/1999/xhtml" style="font-size:32px">\(text)</div>
                  </foreignObject>
                </svg>
                """
        )
        func runs(_ layer: LayerTree.Layer) -> [LayerTree.GlyphRun] {
            layer.contents.flatMap { contents -> [LayerTree.GlyphRun] in
                switch contents {
                case .layer(let child): runs(child)
                case .glyphs(let run): [run]
                default: []
                }
            }
        }
        return runs(Builder(svg: svg).makeLayer())
    }

    @Test
    func inlineElementsCanShareAnAccentedCluster() throws {
        let url = source(try resource("Roboto-Regular.ttf"))
        let css = "@font-face {font-family: Signal; src: \(url); unicode-range: U+00E9}"
        let reference = try labels(css, text: "e&#x301;B")
        try #require(reference.map(\.fontName) == ["RobotoRegular", "Helvetica"])
        let split = try labels(css, text: "e<span>&#x301;</span>B")
        #expect(split.map(\.fontName) == reference.map(\.fontName))
        #expect(split.flatMap(\.glyphs) == reference.flatMap(\.glyphs))
        #expect(split.flatMap(\.positions) == reference.flatMap(\.positions))
    }
    #endif

    @Test
    func fallbackGlyphIdentifiersStayWithTheUnrestrictedPrivateFace() throws {
        let url = source(try resource("SplitA.ttf"))
        let (builder, _, state) = try layout(
            """
            @font-face {font-family: Other; src: local('Courier'); unicode-range: U+03A9}
            @font-face {font-family: Stem; src: \(url)}
            """,
            family: "Other, Stem"
        )
        let attributes = builder.makeTextAttributes(with: state)
        let runs = Builder.makeShapedText("A\u{FE0E}ΩA\u{E0100}", with: attributes)
        try #require(faces(runs) == ["SwiftDrawSplit-Regular", "Courier", "SwiftDrawSplit-Regular"])
        #expect(runs.map(\.fontSlot) == [1, 0, 1])
        #expect(runs.flatMap(\.glyphs).map(\.index) == [0, 2, 3])
    }

    @Test
    func joinControlsInCursiveAndEmojiClustersRemainIntact() {
        let span = NSAttributedString(string: "س\u{200D}لام 👩‍🚀 👩‍👩‍👧‍👦")
        #expect(CGProvider.FontSubsets.preservingLetters(in: span).isEqual(to: span))
    }

    @Test
    func aVariationSelectorCanFallBackToTheBaseInARestrictedFont() throws {
        let url = source(try resource("SplitA.ttf"))
        let (builder, _, state) = try layout(
            "@font-face {font-family: Signal; src: \(url); unicode-range: U+41}"
        )
        let attributes = builder.makeTextAttributes(with: state)
        let text = "A\u{FE0E}A\u{E0100}A"
        let runs = Builder.makeShapedText(text, with: attributes)
        #expect(faces(runs) == Array(repeating: "SwiftDrawSplit-Regular", count: 3))
        let clusters = Builder.makeShapedCharacters(runs, for: text)
        #expect(clusters.count == 3)
        #expect(runs.flatMap(\.glyphs).map(\.index) == [0, 2, 5])
        #expect(clusters.allSatisfy { $0.advance.isApproximately(12.8, tolerance: 0.001) })
    }

    @Test
    func aPlatformEmojiVariationStillUsesTheSystemColorFont() throws {
        let (builder, _, state) = try layout(
            "@font-face {font-family: Signal; src:local('Helvetica'); unicode-range: U+2600-27FF}"
        )
        let text = "❤️☀️"
        let runs = Builder.makeShapedText(text, with: builder.makeTextAttributes(with: state))
        let glyphs = runs.flatMap(\.glyphs)
        #expect(glyphs.map(\.index) == [0, 2])
        #expect(glyphs.allSatisfy { $0.usesColorFont && $0.glyph != 0 })
    }
}
#endif
