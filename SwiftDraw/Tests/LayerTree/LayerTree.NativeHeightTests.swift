// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(CoreText)
import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import SwiftDraw

@Suite(.serialized)
struct NativeHeightTests {
    private func face(_ name: String, size: CGFloat) throws -> CTFont {
        let font = CTFontCreateWithNameAndOptions(name as CFString, size, nil, CGProvider.localFontOptions)
        let actual = CTFontCopyPostScriptName(font) as String
        try #require(actual == name)
        return font
    }

    // The font table and the ink can disagree. Use an independent
    // outline here so the reference also covers Courier and Times.
    private func xTop(_ font: CTFont) throws -> CGFloat {
        var code: UniChar = 0x0078
        var glyph = CGGlyph()
        try #require(CTFontGetGlyphsForCharacters(font, &code, &glyph, 1) && glyph != 0)
        let path = try #require(CTFontCreatePathForGlyph(font, glyph, nil))
        return path.boundingBoxOfPath.maxY
    }

    private func boxes(_ image: SVG) -> [CGRect] {
        image.commands.compactMap { command in
            if case .fill(let path, _) = command { return path.boundingBoxOfPath }
            return nil
        }
    }

    // Preserve the existing 16 × 8 intrinsic-size contract for an unspecified family.
    // An explicit serif still requests a measurement, even with the same size and weight.
    @Test
    func implicitXHeightDoesNotMaskExplicitFamilies() throws {
        let image = try SVG(
            parsingXML: """
                <svg width="2ex" height="1rex">
                  <rect font-family="serif" width="1ex" height="1rex"/>
                  <rect font-family="Helvetica" width="1ex" height="1rex"/>
                  <rect width="1ex" height="1rex"/>
                </svg>
                """,
            limits: .untrusted
        )
        let serif = CGProvider.createCTFont(for: [.name("Times")], size: 16)
        let helvetica = try face("Helvetica", size: 16)
        #expect(image.size == CGSize(width: 16, height: 8))
        let rects = boxes(image)
        try #require(rects.count == 3)
        #expect(rects[0].width.isApproximately((try xTop(serif)), tolerance: 0.001))
        #expect(rects[1].width.isApproximately((try xTop(helvetica)), tolerance: 0.001))
        #expect(rects[2].width == 8)
        #expect(rects.map(\.height) == [8, 8, 8])
    }

    // CSS Fonts 4 §5.2 uses the first face permitting space. Neither a capital
    // letter nor the lowercase x has to lie in its declared range.
    @Test
    func spaceSelectsBothHeightsEvenInVerticalText() throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        let image = try SVG(
            parsingXML: """
                <svg width="4rex" height="3rcap" font-size="35" font-family="Missing-123, Sample, Helvetica">
                  <style>
                    @font-face {font-family: Sample; src:local('Courier'); unicode-range:U+0020}
                    @font-face {font-family: Sample; src:url(data:font/ttf;base64,\(data.base64EncodedString()));
                      unicode-range:U+41-5A,U+78}
                  </style>
                  <rect writing-mode="vertical-rl" text-orientation="upright" width="1ex" height="1cap"/>
                </svg>
                """,
            limits: limits
        )
        let courier = try face("Courier", size: 35)
        let x = (try xTop(courier))
        let cap = CTFontGetCapHeight(courier)
        #expect(image.size.width.isApproximately(4 * x, tolerance: 0.001))
        #expect(image.size.height.isApproximately(3 * cap, tolerance: 0.001))
        let box = try #require(boxes(image).first)
        #expect(box.width.isApproximately(x, tolerance: 0.001))
        #expect(box.height.isApproximately(cap, tolerance: 0.001))
    }

    @Test(arguments: ["ex", "cap"])
    func fontSizeUsesTheParentAndLineHeightUsesTheChild(_ unit: String) throws {
        let image = try SVG(
            parsingXML: """
                <svg width="200" height="200" font-family="Helvetica" font-size="24">
                  <g font-family="Courier" font-size="36">
                    <rect font-family="Helvetica" font-size="2\(unit)" style="line-height:3\(unit)"
                      x="1rex" y="1rcap" width="1em" height="1lh"/>
                  </g>
                </svg>
                """,
            limits: .untrusted
        )
        func height(_ font: CTFont) throws -> CGFloat {
            unit == "ex" ? (try xTop(font)) : CTFontGetCapHeight(font)
        }
        let root = try face("Helvetica", size: 24)
        let parent = try face("Courier", size: 36)
        let size = CGFloat(Float(2 * (try height(parent))))
        let child = try face("Helvetica", size: size)
        let box = try #require(boxes(image).first)
        #expect(box.minX.isApproximately((try xTop(root)), tolerance: 0.001))
        #expect(box.minY.isApproximately(CTFontGetCapHeight(root), tolerance: 0.001))
        #expect(box.width.isApproximately(size, tolerance: 0.001))
        #expect(box.height.isApproximately(3 * (try height(child)), tolerance: 0.001))
    }

    @Test
    func privateMetricsAreSharedAcrossRootGeometryAndInheritedDashes() throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let provider = try #require(CGDataProvider(data: data as CFData))
        let graphics = try #require(CGFont(provider))
        let root = CTFontCreateWithGraphicsFont(graphics, 32, nil, nil)
        let parent = CTFontCreateWithGraphicsFont(graphics, 26, nil, nil)
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = data.count
        let image = try SVG(
            parsingXML: """
                <svg width="8ex" height="5cap" font-family="Private" font-size="32">
                  <style>@font-face {font-family:Private; src:url(data:font/ttf;base64,\(data.base64EncodedString()))}
                  </style>
                  <g font-size="26" stroke-dasharray="1ex 1cap 1rex 1rcap">
                    <path font-family="Courier" font-size="12" d="M2 20 H120" fill="none" stroke="black"/>
                  </g>
                </svg>
                """,
            limits: limits
        )
        #expect(image.size.width.isApproximately(8 * (try xTop(root)), tolerance: 0.001))
        #expect(image.size.height.isApproximately(5 * CTFontGetCapHeight(root), tolerance: 0.001))
        let dashes = image.commands.compactMap { command -> [CGFloat]? in
            if case .setLineDash(_, let lengths) = command, !lengths.isEmpty { return lengths }
            return nil
        }
        let lengths = try #require(dashes.first)
        try #require(lengths.count == 4)
        #expect(lengths[0].isApproximately((try xTop(parent)), tolerance: 0.001))
        #expect(lengths[1].isApproximately(CTFontGetCapHeight(parent), tolerance: 0.001))
        #expect(lengths[2].isApproximately((try xTop(root)), tolerance: 0.001))
        #expect(lengths[3].isApproximately(CTFontGetCapHeight(root), tolerance: 0.001))
    }

    @Test(arguments: ["ex", "rex", "cap", "rcap"])
    func onlyNonzeroLengthsAtPositiveSizesConsumeFontBytes(_ unit: String) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "SplitA.ttf"))
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 0
        func origin(_ factor: Int, size: Int) throws -> CGFloat {
            let image = try SVG(
                parsingXML: """
                    <svg width="100" height="100" font-family="Private" font-size="\(size)">
                      <style>@font-face {font-family:Private; unicode-range:U+20;
                        src:url(data:font/ttf;base64,\(data.base64EncodedString()))}</style>
                      <rect x="\(factor)\(unit)" width="8" height="8"/>
                    </svg>
                    """,
                limits: limits
            )
            return try #require(boxes(image).first).minX
        }
        #expect(try origin(0, size: 32) == 0)
        #expect(try origin(1, size: 0) == 0)
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 0)) { _ = try origin(1, size: 32) }
    }
}
#endif
