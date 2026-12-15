// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import Foundation
import Testing
@testable import SwiftDraw

/// Both fonts advertise the same names. Both map their only letter to glyph 1.
/// At 40 pt A draws an 8 × 28 stem with a 16 pt advance. B draws a 24 × 8 bar
/// with a 32 pt advance. A name or glyph ID alone cannot recover the right outline.
struct LayerTreeSplitFontTests {
    enum Source: CaseIterable {
        case subsets, overlapping, families
    }

    enum Placement: CaseIterable {
        case natural, spaced, fitted, path

        var text: String {
            switch self {
            case .natural:
                return #"<text x="10" y="40">ABBA</text>"#
            case .spaced:
                return #"<text x="10" y="40" letter-spacing="2">ABBA</text>"#
            case .fitted:
                return #"<text x="10" y="40" textLength="48" lengthAdjust="spacingAndGlyphs">ABBA</text>"#
            case .path:
                return ##"""
                    <defs><path id="line" d="M10 40 H114"/></defs>
                    <text><textPath href="#line">ABBA</textPath></text>
                    """##
            }
        }

        var rectangles: [CGRect] {
            let starts: [Int]
            switch self {
            case .natural, .path: starts = [14, 30, 62, 94]
            case .spaced: starts = [14, 32, 66, 100]
            case .fitted: starts = [12, 20, 36, 52]
            }
            return starts.enumerated().map { index, x in
                let tall = index == 0 || index == 3
                let height = tall ? 28 : 8
                let width = (tall ? 8 : 24) / (self == .fitted ? 2 : 1)
                return CGRect(x: x, y: 40 - height, width: width, height: height)
            }
        }
    }

    private func mask(_ draw: (CGContext) -> Void) throws -> Data {
        let (width, height) = (232, 104)
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 2, y: -2)
        draw(context)
        let bytes = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return Data((0..<(width * height)).map { bytes[$0 * 4 + 3] >= 128 ? 1 : 0 })
    }

    private func svg(_ placement: Placement, _ source: Source, reverse: Bool, body: String? = nil) throws -> SVG {
        let letters = reverse ? ["B", "A"] : ["A", "B"]
        func alias(_ letter: String) -> String {
            source == .families ? "Split" + letter : "Split"
        }
        let family = source == .families ? letters.map(alias).joined(separator: ", ") : "Split"
        let css = try letters.map { letter in
            let range = "unicode-range: U+" + (letter == "A" ? "41" : "42") + ";"
            let url = try Bundle.test.url(forResource: "Split" + letter + ".ttf")
            let encoded = try Data(contentsOf: url).base64EncodedString()
            return """
                @font-face { font-family: \(alias(letter)); \(source == .subsets ? range : "")
                    src: url(data:font/ttf;base64,\(encoded)); }
                """
        }.joined(separator: "\n")
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="116" height="52" font-size="40" font-family="\(family)">
              <style>\(css)</style>
              \(body ?? placement.text)
            </svg>
            """
        return try SVG(parsingXML: xml, limits: .untrusted)
    }

    @Test(arguments: Source.allCases, Placement.allCases)
    func eachPositionedGlyphUsesItsOwnFont(_ source: Source, _ placement: Placement) throws {
        let expected = try mask { context in context.fill(placement.rectangles) }
        try #require(expected.contains(1))
        for reverse in [false, true] {
            let image = try svg(placement, source, reverse: reverse)
            let actual = try mask { context in context.draw(image) }
            #expect(actual == expected, "Reverse source order \(reverse)")
        }
    }

    /// Count ink per scan line independently of the platform's choice of baseline.
    private func rowWidths(_ image: SVG) throws -> [Int: Int] {
        let pixels = try mask { context in context.draw(image) }
        var rows = [Int: Int]()
        for start in stride(from: 0, to: pixels.count, by: 232) {
            let opaque = pixels[start..<(start + 232)].reduce(0) { $0 + Int($1) }
            if opaque > 0 { rows[opaque, default: 0] += 1 }
        }
        return rows
    }

    @Test(arguments: [false, true])
    func uprightLabelsUseBothOutlines(_ reverse: Bool) throws {
        let body = """
            <text writing-mode="vertical-rl" text-orientation="upright" x="52" y="4" font-size="20">AB</text>
            """
        let image = try svg(.natural, .subsets, reverse: reverse, body: body)
        // At half the font size and double resolution, one design unit of the
        // 40-point reference rectangles corresponds to one pixel here.
        #expect(try rowWidths(image) == [8: 28, 24: 8])
    }

    #if canImport(ImageIO)
    @Test(arguments: [false, true])
    func labelsKeepTheSelectionAcrossInlineStyles(_ reverse: Bool) throws {
        let body = """
            <foreignObject width="116" height="52">
              <div xmlns="http://www.w3.org/1999/xhtml" style="font: 40px/48px Split">A<span>BB</span>A</div>
            </foreignObject>
            """
        let image = try svg(.natural, .subsets, reverse: reverse, body: body)
        // Two stems continue above both bars. All four share the same baseline.
        #expect(try rowWidths(image) == [32: 40, 128: 16])
    }
    #endif

    @Test(arguments: ["\u{200C}", "\u{200D}", "\u{FE0E}", "\u{E0100}"])
    func aDefaultIgnorableAfterTheBaseKeepsItsPrivateFallback(_ scalar: String) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "SplitA.ttf"))
        let css = """
            @font-face {font-family: Other; src:local('Courier'); unicode-range:U+03A9}
            @font-face {font-family: Stem; src:url(data:font/ttf;base64,\(data.base64EncodedString()))}
            """
        for extra in ["", "letter-spacing=\"2\""] {
            let xml = """
                <svg xmlns="http://www.w3.org/2000/svg" width="116" height="52" font-size="40">
                  <style>\(css)</style>
                  <text font-family="Other, Stem" x="10" y="40" \(extra)>A\(scalar)</text>
                </svg>
                """
            let image = try SVG(parsingXML: xml, limits: .untrusted)
            let painted = try mask { context in context.draw(image) }
            let expected = try mask { context in context.fill(CGRect(x: 14, y: 12, width: 8, height: 28)) }
            #expect(painted == expected, "Attributes \(extra)")
        }
    }

    @Test(arguments: [
        #"<text x="4" y="32">ABCD</text>"#,
        #"<text x="4" y="32" letter-spacing="2">A<tspan fill="red">BC</tspan>D</text>"#,
        #"<text x="4" y="32" text-decoration="underline">ABCD</text>"#,
        ##"<defs><path id="p" d="M4 32 h120"/></defs><text><textPath href="#p">ABCD</textPath></text>"##,
        #"<foreignObject width="120" height="52"><div xmlns="http://www.w3.org/1999/xhtml">ABCD</div></foreignObject>"#,
    ])
    func onlyPotentialMatchesConsumeFontBytes(_ body: String) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "SplitA.ttf"))
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        func render(_ range: String) throws -> SVG {
            let xml = """
                <svg width="160" height="64" xmlns="http://www.w3.org/2000/svg" font-family="Latin, Helvetica">
                  <style>@font-face {font-family: Latin; unicode-range: \(range);
                    src: url(data:font/ttf;base64,\(data.base64EncodedString()))}</style>
                  \(body)
                </svg>
                """
            return try SVG(parsingXML: xml, limits: limits)
        }
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 0)) { try render("U+41") }
        let other = try render("U+370-3FF")
        #expect(!other.commands.isEmpty)
    }
}
#endif
