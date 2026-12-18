// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing

@testable import SwiftDrawDOM

struct ParserXMLColorFunctionTests {

    private func parse(_ text: String) throws -> DOM.Color {
        try XMLParser().parseFill(text).getColor()
    }

    /// 8-bit sRGB channels and alpha, or Display P3 ones for a colour outside sRGB
    private func levels(_ color: DOM.Color) -> (space: String, values: [Int], alpha: Float) {
        func level(_ value: Float) -> Int { Int((value * 255).rounded()) }
        switch color {
        case .rgbi(let r, let g, let b, let a): return ("srgb", [Int(r), Int(g), Int(b)], a)
        case .rgbf(let r, let g, let b, let a): return ("srgb", [level(r), level(g), level(b)], a)
        case .p3(let r, let g, let b, let a): return ("p3", [level(r), level(g), level(b)], a)
        case .hex(let r, let g, let b): return ("srgb", [Int(r), Int(g), Int(b)], 1)
        case .keyword(let keyword): return ("srgb", [keyword.rgbi.0, keyword.rgbi.1, keyword.rgbi.2].map(Int.init), 1)
        case .none: return ("none", [], 0)
        case .currentColor: return ("currentColor", [], 1)
        }
    }

    // The coordinates of `green` (0, 128, 0) are those of the CSS Color web platform tests.
    @Test(
        arguments: [
            ("hsl(120deg 100% 25.1%)", [0, 128, 0]),
            ("hsl(0.33333turn 100% 25.1%)", [0, 128, 0]),
            ("hsl(133.3333grad 100% 25.1%)", [0, 128, 0]),
            ("hsl(2.0943951rad 100% 25.1%)", [0, 128, 0]),
            ("hsl(120 100 25.1)", [0, 128, 0]),
            ("hsl(-240, 100%, 25.1%)", [0, 128, 0]),
            ("hwb(120 0% 49.8%)", [0, 128, 0]),
            ("hwb(0 60% 60%)", [128, 128, 128]),
            ("lab(46.2775% -47.5621 48.5837)", [0, 128, 0]),
            ("LAB(46.2775 -47.5621 48.5837)", [0, 128, 0]),
            ("lch(46.2775% 67.9892 134.3912)", [0, 128, 0]),
            ("oklab(51.975% -0.1403 0.10768)", [0, 128, 0]),
            ("oklch(0.51975 0.17686 142.495deg)", [0, 128, 0]),
            ("oklch(51.975% 44.215% 142.495)", [0, 128, 0]),
            ("color(srgb 0 0.50196 0)", [0, 128, 0]),
            ("color(srgb 0% 50.196% none)", [0, 128, 0]),
            ("color(srgb-linear 0 0.21586 0)", [0, 128, 0]),
            ("color(xyz 0.07719 0.15438 0.02573)", [0, 128, 0]),
            ("color(xyz-d50 0.08314 0.15475 0.02096)", [0, 128, 0]),
            ("rgb(none 128 none)", [0, 128, 0]),
            ("rgb(0% 128 0)", [0, 128, 0]),
            ("rgb(100% 50% 0%)", [255, 128, 0]),
        ] as [(String, [Int])]
    )
    func convertsToSRGB(_ text: String, _ expected: [Int]) throws {
        let color = try levels(parse(text))
        #expect(color.space == "srgb")
        #expect(color.values == expected)
        #expect(color.alpha == 1)
    }

    @Test(arguments: [
        ("hsl(0 0% 0% / 50%)", 0.5), ("hwb(0 0% 0% / 0.5)", 0.5), ("lab(50% 0 0 / .5)", 0.5),
        ("oklch(50% 0 0 / 150%)", 1), ("color(srgb 0 0 0 / 0.5)", 0.5), ("color(display-p3 0 0 0 / 50%)", 0.5),
        ("rgb(1 2 3 / none)", 0),
    ])
    func readsAlpha(_ text: String, _ expected: Float) throws {
        #expect(try levels(parse(text)).alpha == expected)
    }

    @Test
    func displayP3KeepsWhatSRGBCannotShow() throws {
        #expect(try parse("color(display-p3 1 0 0 / 0.5)") == .p3(1, 0, 0, 0.5))
        #expect(try parse("color(display-p3 100% 50% 0%)") == .p3(1, 0.5, 0, 1))
        // the P3 green primary, written in two other ways
        let green = try levels(parse("oklch(84.88% 0.3685 145.645)"))
        #expect(green.space == "p3")
        #expect(green.values == [0, 255, 0])
        #expect(try levels(parse("color(srgb -0.5116 1.0183 -0.3107)")).space == "p3")
    }

    // draw.io writes every colour like this
    @Test(
        arguments: [
            ("light-dark(#ffffff, #121212)", .hex(255, 255, 255)),
            ("light-dark(rgb(0, 0, 0), rgb(255, 255, 255))", .rgbi(0, 0, 0, 1)),
            ("Light-Dark(light-dark(red, blue), green)", .keyword(.red)),
            ("light-dark(currentColor, white)", .currentColor),
            ("light-dark(transparent, white)", .none),
        ] as [(String, DOM.Color)]
    )
    func lightDarkTakesTheLightColor(_ text: String, _ expected: DOM.Color) throws {
        #expect(try parse(text) == expected)
    }

    @Test(
        arguments: [
            ("color-mix(in srgb, red, blue)", [128, 0, 128], 1),
            ("color-mix(in srgb, red 25%, blue)", [64, 0, 191], 1),
            ("color-mix(in srgb, red, 25% blue)", [191, 0, 64], 1),
            ("color-mix(in srgb, red 20%, blue 20%)", [128, 0, 128], 0.4),
            ("color-mix(in srgb, #0969da 40%, transparent)", [9, 105, 218], 0.4),
            ("color-mix(in srgb, rgb(255 0 0 / 0.5), blue)", [85, 0, 170], 0.75),
            ("color-mix(in srgb-linear, white, black)", [188, 188, 188], 1),
            ("color-mix(in oklab, white, black)", [99, 99, 99], 1),
            ("color-mix(in lab, white, black)", [119, 119, 119], 1),
            ("color-mix(in hsl, red, lime)", [255, 255, 0], 1),
            ("color-mix(in hsl longer hue, red, lime)", [0, 0, 255], 1),
            ("color-mix(in hwb, white, blue)", [128, 128, 255], 1),
            ("color-mix(in display-p3, white, black)", [128, 128, 128], 1),
            ("color-mix(in xyz, white 100%, black)", [255, 255, 255], 1),
            ("color-mix(in srgb, color-mix(in srgb, red, blue), white)", [191, 128, 191], 1),
        ] as [(String, [Int], Float)]
    )
    func mixesColors(_ text: String, _ expected: [Int], _ alpha: Float) throws {
        let color = try levels(parse(text))
        #expect(color.values == expected)
        #expect(abs(color.alpha - alpha) < 0.0001)
    }

    @Test
    func mixingTwoTransparentColorsIsTransparent() throws {
        #expect(try parse("color-mix(in srgb, transparent, rgb(1 2 3 / 0))") == .none)
    }

    @Test(arguments: [
        "hsl(120, 100, 25)", "hsl(120px 100% 25%)", "hsl(50% 100% 25%)", "hwb(120, 0%, 50%)", "lab(1, 2, 3)",
        "lab(50% 0deg 0)", "oklch(50% 0)", "color(srgb 0 0)", "color(unknown 0 0 0)", "color(oklab 0 0 0)",
        "rgb(1 2, 3)", "rgb(1, 2 3)", "rgb(1 2 3 0.5)", "rgb(1 2 3 /)", "rgb()", "rgb(\"1\" 2 3)", "rgb(1 2 3",
        "rgb(from red r g b)", "light-dark(red)", "light-dark(red, bad)", "light-dark(red, blue, lime)",
        "light-dark(url(#a), red)", "color-mix(red, blue)", "color-mix(in srgb, red)",
        "color-mix(in srgb shorter hue, red, blue)", "color-mix(in srgb, red 0%, blue 0%)",
        "color-mix(in srgb, red 120%, blue)", "color-mix(in srgb, currentColor, blue)",
    ])
    func rejects(_ text: String) {
        #expect(throws: (any Error).self) { try parse(text) }
    }

    @Test
    func nestingIsLimited() {
        let text = String(repeating: "light-dark(", count: 40) + "red" + String(repeating: ", red)", count: 40)
        #expect(throws: (any Error).self) { try parse(text) }
    }
}
