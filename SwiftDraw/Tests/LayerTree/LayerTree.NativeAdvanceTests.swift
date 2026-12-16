// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
import Testing
import SwiftDrawDOM
@testable import SwiftDraw

// Reference lookups bypass SwiftDraw's font-server lock. Avoid parallel pressure on Core Text.
@Suite(.serialized)
struct NativeAdvanceTests {
    private let zero: UniChar = 0x0030
    private let water: UniChar = 0x6C34

    private func installed(_ name: String, at size: CGFloat) -> CTFont {
        CTFontCreateWithNameAndOptions(name as CFString, size, nil, CGProvider.localFontOptions)
    }

    private func advance(
        _ code: UniChar,
        in name: String,
        at size: CGFloat,
        orientation: CTFontOrientation = .horizontal
    ) throws -> CGFloat {
        let font = installed(name, at: size)
        let actual = CTFontCopyPostScriptName(font) as String
        try #require(actual == name)
        var character = code
        var glyph = CGGlyph()
        let found = CTFontGetGlyphsForCharacters(font, &character, &glyph, 1)
        try #require(found && glyph != 0)
        let value = CGFloat(CTFontGetAdvancesForGlyphs(font, orientation, &glyph, nil, 1))
        try #require(value.isFinite && value > 0)
        return value
    }

    // Use one installed CJK face with real vertical metrics for both glyphs.
    // Do not depend on the machine's preferred language or optional font downloads.
    private func verticalFace() throws -> String {
        let names = ["PingFangSC-Regular", "PingFangTC-Regular", "HiraginoSans-W3", "HiraginoSansGB-W3"]
        let match = names.first { name in
            let font = installed(name, at: 32)
            guard CTFontCopyPostScriptName(font) as String == name,
                CTFontCopyTable(font, CTFontTableTag(kCTFontTableVhea), []) != nil
            else { return false }
            let characters = CTFontCopyCharacterSet(font)
            return CFCharacterSetIsLongCharacterMember(characters, UInt32(zero))
                && CFCharacterSetIsLongCharacterMember(characters, UInt32(water))
        }
        return try #require(match)
    }

    private func boxes(_ image: SVG) -> [CGRect] {
        image.commands.compactMap { command in
            if case .fill(let path, _) = command { return path.boundingBoxOfPath }
            return nil
        }
    }

    @Test(arguments: [17.5, 31, 63] as [CGFloat])
    func zeroUsesTheRequestedSizeAndFirstUsableFamily(_ size: CGFloat) throws {
        let image = try SVG(
            parsingXML: """
                <svg width="8rch" height="8ch" font-size="\(size)" font-family="Missing-SwiftDraw-123, Courier">
                  <rect x="1rch" y=".5ch" width="1ch" height="1rch" font-size="41" font-family="Helvetica"/>
                </svg>
                """,
            limits: .untrusted
        )
        let root = try advance(zero, in: "Courier", at: size)
        let child = try advance(zero, in: "Helvetica", at: 41)
        #expect(image.size.width.isApproximately(8 * root, tolerance: 0.001))
        #expect(image.size.height.isApproximately(8 * root, tolerance: 0.001))
        let box = try #require(boxes(image).first)
        #expect(box.minX.isApproximately(root, tolerance: 0.001))
        #expect(box.minY.isApproximately(child / 2, tolerance: 0.001))
        #expect(box.width.isApproximately(child, tolerance: 0.001))
        #expect(box.height.isApproximately(root, tolerance: 0.001))
    }

    @Test
    func zeroRemeasuresWhenOnlyTheFaceChanges() throws {
        let image = try SVG(
            parsingXML: """
                <svg width="100" height="100" font-family="Digits" font-size="38">
                  <style>
                    @font-face {font-family: Digits; src:local('Helvetica'); unicode-range:U+0030}
                    @font-face {font-family: Digits; src:local('Courier'); unicode-range:U+0030;
                      font-weight:700; font-style:italic}
                  </style>
                  <rect width="1ch" height="1rch"/>
                  <rect width="1ch" height="1rch" font-weight="700" font-style="italic"/>
                </svg>
                """,
            limits: .untrusted
        )
        let regular = try advance(zero, in: "Helvetica", at: 38)
        let alternate = try advance(zero, in: "Courier", at: 38)
        let rects = boxes(image)
        try #require(rects.count == 2)
        #expect(rects[0].width.isApproximately(regular, tolerance: 0.001))
        #expect(rects[1].width.isApproximately(alternate, tolerance: 0.001))
        #expect(rects[1].height.isApproximately(regular, tolerance: 0.001))
    }

    @Test
    func fontSizeUsesTheParentButLineHeightUsesTheNewFont() throws {
        let image = try SVG(
            parsingXML: """
                <svg width="200" height="200" font-size="24" font-family="Helvetica">
                  <g font-family="Courier" font-size="36">
                    <rect font-family="Helvetica" font-size="2ch" style="line-height:2ch"
                      x="1rch" y="1ch" width="1em" height="1lh"/>
                  </g>
                </svg>
                """,
            limits: .untrusted
        )
        let root = try advance(zero, in: "Helvetica", at: 24)
        let size = try advance(zero, in: "Courier", at: 36) * 2
        let local = try advance(zero, in: "Helvetica", at: size)
        let box = try #require(boxes(image).first)
        #expect(box.minX.isApproximately(root, tolerance: 0.001))
        #expect(box.minY.isApproximately(local, tolerance: 0.001))
        #expect(box.width.isApproximately(size, tolerance: 0.001))
        #expect(box.height.isApproximately(2 * local, tolerance: 0.001))
    }

    @Test(arguments: ["vertical-lr", "vertical-rl"])
    func orientationIsResolvedSeparatelyForTheRootAndEachGlyph(_ mode: String) throws {
        let name = try verticalFace()
        let image = try SVG(
            parsingXML: """
                <svg width="4rch" height="4ric" style="font:32px Han;writing-mode:\(mode);text-orientation:upright">
                  <style>@font-face { font-family: Han; src: local('\(name)'); unicode-range: U+30,U+6C34 }</style>
                  <rect text-orientation="mixed" x="1rch" y="1ric" width="1ch" height="1ic"/>
                  <rect text-orientation="sideways" width="1ch" height="1ic"/>
                  <rect writing-mode="horizontal-tb" font-size="47" x="1rch" y="1ric" width="1ch" height="1ic"/>
                </svg>
                """,
            limits: .untrusted
        )
        let upright = try advance(zero, in: name, at: 32, orientation: .vertical)
        let sideways = try advance(zero, in: name, at: 32)
        let verticalWater = try advance(water, in: name, at: 32, orientation: .vertical)
        let horizontalWater = try advance(water, in: name, at: 32)
        let localZero = try advance(zero, in: name, at: 47)
        let localWater = try advance(water, in: name, at: 47)
        #expect(image.size.width.isApproximately(4 * upright, tolerance: 0.001))
        #expect(image.size.height.isApproximately(4 * verticalWater, tolerance: 0.001))
        let rects = boxes(image)
        try #require(rects.count == 3)
        #expect(rects[0].minX.isApproximately(upright, tolerance: 0.001))
        #expect(rects[0].minY.isApproximately(verticalWater, tolerance: 0.001))
        #expect(rects[0].width.isApproximately(sideways, tolerance: 0.001))
        #expect(rects[0].height.isApproximately(verticalWater, tolerance: 0.001))
        #expect(rects[1].width.isApproximately(sideways, tolerance: 0.001))
        #expect(rects[1].height.isApproximately(horizontalWater, tolerance: 0.001))
        #expect(rects[2].minX.isApproximately(upright, tolerance: 0.001))
        #expect(rects[2].minY.isApproximately(verticalWater, tolerance: 0.001))
        #expect(rects[2].width.isApproximately(localZero, tolerance: 0.001))
        #expect(rects[2].height.isApproximately(localWater, tolerance: 0.001))
    }

    // The fixture's sole character is A. The requested character can be admitted by
    // unicode-range while the glyph is absent, so both checks have to succeed.
    @Test
    func aMissingGlyphContinuesInsideTheFamilyAndThenToTheNextFamily() throws {
        let name = try verticalFace()
        let data = try Data(contentsOf: Bundle.test.url(forResource: "SplitA.ttf"))
        let xml = """
            <svg width="2ch" height="3ic" font-size="35" font-family="Subset, Han, Helvetica">
              <style>
                @font-face {font-family: Han; src:local('\(name)'); unicode-range:U+6C34}
                @font-face {font-family: Subset; src:local('Courier'); unicode-range:U+0030}
                @font-face {font-family: Subset; src:url(data:font/ttf;base64,\(data.base64EncodedString()));
                  unicode-range:U+30,U+6C34}
                @font-face {font-family: Subset; src:local('Helvetica'); unicode-range:U+0020}
              </style>
              <rect width="1rch" height="1ric"/>
            </svg>
            """
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = data.count
        let image = try SVG(parsingXML: xml, limits: limits)
        let digit = try advance(zero, in: "Courier", at: 35)
        let ideograph = try advance(water, in: name, at: 35)
        #expect(image.size.width.isApproximately(2 * digit, tolerance: 0.001))
        #expect(image.size.height.isApproximately(3 * ideograph, tolerance: 0.001))
        let box = try #require(boxes(image).first)
        #expect(box.width.isApproximately(digit, tolerance: 0.001))
        #expect(box.height.isApproximately(ideograph, tolerance: 0.001))
        limits.maxFontBytes = data.count - 1
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: data.count - 1)) {
            _ = try SVG(parsingXML: xml, limits: limits)
        }
    }

    // A full-width ideograph can happen to measure exactly the 1em fallback.
    // Bound font bytes to prove each unit actually searches for its own glyph.
    @Test(arguments: ["ch", "rch", "ic", "ric"])
    func onlyEligibleFacesUpToTheFirstGlyphConsumeFontBytes(_ unit: String) throws {
        let digit = unit.hasSuffix("ch")
        let target = digit ? "U+0030" : "U+6C34"
        let other = digit ? "U+6C34" : "U+0030"
        let name = try (digit ? "Courier" : verticalFace())
        let expected = try advance(digit ? zero : water, in: name, at: 33)
        let data = try Data(contentsOf: Bundle.test.url(forResource: "SplitA.ttf"))
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        func render(_ range: String, families: String) throws -> SVG {
            let xml = """
                <svg width="1\(unit)" height="80" font-size="33" font-family="\(families)">
                  <style>
                    @font-face {font-family: Private; src:url(data:font/ttf;base64,\(data.base64EncodedString()));
                      unicode-range:\(range)}
                    @font-face {font-family: Local; src:local('\(name)'); unicode-range:\(target)}
                  </style>
                </svg>
                """
            return try SVG(parsingXML: xml, limits: limits)
        }
        let excluded = try render("U+20,\(other)", families: "Private, Local")
        let unused = try render(target, families: "Local, Private")
        #expect(excluded.size.width.isApproximately(expected, tolerance: 0.001))
        #expect(unused.size.width.isApproximately(expected, tolerance: 0.001))
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 0)) {
            _ = try render(target, families: "Private, Local")
        }
    }

    @Test(arguments: ["ch", "rch", "ic", "ric"])
    func zeroFactorsAndZeroSizesDoNotLoadAnyFont(_ unit: String) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        func origin(_ factor: Int, size: Int) throws -> CGFloat {
            let xml = """
                <svg width="80" height="80" font-family="Private" font-size="\(size)">
                  <style>@font-face {font-family: Private; src:url(data:font/ttf;base64,\(data.base64EncodedString()))}
                  </style>
                  <rect x="\(factor)\(unit)" width="8" height="8"/>
                </svg>
                """
            let image = try SVG(parsingXML: xml, limits: limits)
            return try #require(boxes(image).first).minX
        }
        #expect(try origin(0, size: 32) == 0)
        #expect(try origin(1, size: 0) == 0)
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 0)) { _ = try origin(1, size: 32) }
    }

    @Test
    func outOfBoundsFontSizesUseThePortableAdvancesBeforeOpeningAnyFace() throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        let image = try SVG(
            parsingXML: """
                <svg width="1ch" height="1ic" font-size="4098" font-family="Private">
                  <style>@font-face {font-family: Private; src:url(data:font/ttf;base64,\(data.base64EncodedString()))}
                  </style>
                  <rect writing-mode="vertical-rl" text-orientation="upright" width=".25ch" height=".25ric"/>
                </svg>
                """,
            limits: limits
        )
        #expect(image.size == CGSize(width: 2049, height: 4098))
        #expect(boxes(image) == [CGRect(x: 0, y: 0, width: 1024.5, height: 1024.5)])
    }

    @Test
    func advanceUsesTheMatchedGlyphBeforeSyntheticOverpainting() throws {
        let image = try SVG(
            parsingXML: """
                <svg width="1ch" height="100" font-family="Numbers" font-weight="bold" font-size="72">
                  <style>@font-face {font-family: Numbers; src:local("Courier"); font-weight:400}</style>
                  <rect width="1ch" height="1rch" style="writing-mode:vertical-rl;text-orientation:upright"/>
                </svg>
                """,
            limits: .untrusted
        )
        let glyphWidth = try advance(zero, in: "Courier", at: 72)
        let glyphHeight = try advance(zero, in: "Courier", at: 72, orientation: .vertical)
        let box = try #require(boxes(image).first)
        #expect(image.size.width.isApproximately(glyphWidth, tolerance: 0.001))
        #expect(box.width.isApproximately(glyphHeight, tolerance: 0.001))
        #expect(box.height.isApproximately(glyphWidth, tolerance: 0.001))
    }

    @Test
    func aRepeatedLookupCanReuseBothAnAdvanceAndAMissingGlyph() throws {
        let fonts = LayerTree.Builder.DocumentFonts(styles: [])
        let style = DOM.FontMetrics(size: 24)
        let digit = DOM.FontMeasurement.advance("0", vertical: false)
        let ideograph = DOM.FontMeasurement.advance("水", vertical: false)
        let expected = try #require(fonts.measure(digit, for: style))
        try #require(fonts.measure(ideograph, for: style) == nil)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 256
        try SVGExecution.run(limits: limits) {
            for _ in 0..<12 {
                #expect(fonts.measure(digit, for: style) == expected)
                #expect(fonts.measure(ideograph, for: style) == nil)
            }
        }
        let upright = DOM.FontMeasurement.advance("0", vertical: true)
        #expect(throws: SVG.LimitError(resource: .work, limit: 256)) {
            try SVGExecution.run(limits: limits) {
                _ = fonts.measure(upright, for: style)
            }
        }
        // Exhaustion is local to that operation and must not become a cached miss.
        let height = try #require(fonts.measure(upright, for: style))
        #expect(height > expected)
    }
}
#endif
