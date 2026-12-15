//
//  LayerTree.FontWeightTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 15/11/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

@testable import SwiftDraw
@testable import SwiftDrawDOM
import Foundation
import Testing

struct LayerTreeFontWeightTests {

    private func textAttributes(_ body: String, styles: String = "") throws -> [LayerTree.TextAttributes] {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><style>\(styles)</style>\(body)</svg>
                """
        )
        func collect(_ layer: LayerTree.Layer) -> [LayerTree.TextAttributes] {
            layer.contents.flatMap { contents -> [LayerTree.TextAttributes] in
                switch contents {
                case let .text(_, _, attributes): return [attributes]
                case .layer(let child): return collect(child)
                default: return []
                }
            }
        }
        return collect(LayerTree.Builder(svg: svg).makeLayer())
    }

    @Test
    func weightAndStyleAreInheritedAndResolved() throws {
        let attributes = try textAttributes(
            #"""
            <text>a</text>
            <g font-weight="bold" font-style="italic">
              <text>b</text>
              <text font-weight="bolder">c</text>
              <text font-weight="lighter" font-style="normal">d</text>
              <g font-weight="300"><text font-weight="bolder">e</text></g>
            </g>
            """#
        )
        #expect(attributes.map(\.weight) == [400, 700, 900, 400, 400])  // lighter of 700 is 400
        #expect(attributes.map(\.isItalic) == [false, true, true, false, true])
    }

    private func face(_ name: String, _ weight: ClosedRange<Int>, _ style: DOM.FontStyle = .normal) -> DOM.FontFace {
        DOM.FontFace(family: "F", src: .local(name), weight: weight, style: style)
    }

    private func match(_ faces: [DOM.FontFace], weight: Int, style: DOM.FontStyle = .normal) -> [String] {
        LayerTree.Builder.matchFontFaces(faces, weight: weight, style: style).map {
            if case .local(let name)? = $0.src.first { return name }
            return "?"
        }
    }

    // CSS Fonts 4 §5.2 step 4
    @Test
    func matchesWeightLikeCSS() {
        let faces = [face("300", 300...300), face("400", 400...400), face("500", 500...500), face("700", 700...700)]
        #expect(match(faces, weight: 400) == ["400"])
        #expect(match(faces, weight: 450) == ["500"])  // 400–500: heavier up to 500 first
        #expect(match(faces, weight: 600) == ["700"])  // above 500: heavier first
        #expect(match(faces, weight: 200) == ["300"])  // below 400: nothing lighter, so heavier
        #expect(match(faces, weight: 900) == ["700"])  // above 500: nothing heavier, so lighter
        #expect(match([face("300", 300...300), face("700", 700...700)], weight: 450) == ["300"])  // then lighter
        // then heavier past 500
        #expect(match([face("700", 700...700), face("900", 900...900)], weight: 450) == ["700"])
    }

    @Test
    func variableFaceRangeContainsWeight() {
        #expect(match([face("var", 100...900), face("700", 700...700)], weight: 650) == ["var"])
    }

    @Test
    func matchesStyleBeforeWeight() {
        let faces = [face("regular", 400...400), face("bold", 700...700), face("italic", 400...400, .italic)]
        #expect(match(faces, weight: 700, style: .italic) == ["italic"])
        #expect(match(faces, weight: 400, style: .oblique) == ["italic"])
        #expect(match([face("regular", 400...400)], weight: 400, style: .italic) == ["regular"])
    }

    @Test
    func keepsEveryFaceOfTheBestWeight() {
        // faces split by unicode-range share a weight and all cascade
        let faces = [face("latin", 500...500), face("cyrillic", 500...500), face("regular", 400...400)]
        #expect(match(faces, weight: 500) == ["latin", "cyrillic"])
    }

    @Test
    func fontFaceIsChosenByWeight() throws {
        let styles = """
            @font-face { font-family: 'F'; font-weight: 400; src: url(data:font/truetype;base64,AAAA) format('truetype'); }
            @font-face { font-family: 'F'; font-weight: 700; src: url(data:font/truetype;base64,AAAAAA==) format('truetype'); }
            """
        let attributes = try textAttributes(
            #"<text font-family="F">a</text><text font-family="F" font-weight="bold">b</text>"#,
            styles: styles
        )
        #expect(
            attributes.map(\.font) == [
                [.truetype(Data(base64Encoded: "AAAA")!)], [.truetype(Data(base64Encoded: "AAAAAA==")!)],
            ]
        )
    }
}

#if canImport(CoreText)
import CoreText

struct CGProviderFontWeightTests {

    private func postScriptName(_ family: String, weight: Int, italic: Bool = false) -> String {
        let font = CGProvider.createCTFont(for: [.name(family)], size: 12, weight: weight, isItalic: italic)
        return CTFontCopyPostScriptName(font) as String
    }

    @Test(arguments: [(400, false), (700, true)] as [(Int, Bool)])
    func systemUIUsesThePlatformFaceForMetricsAndShaping(weight: Int, italic: Bool) throws {
        let reference = try #require(CTFontCreateUIFontForLanguage(.system, 16, nil))
        let family = CTFontCopyFamilyName(reference) as String
        let result = CGProvider.createFont(
            for: [.name("SwiftDrawNoSuchFamily"), .systemUI, .name("Courier")],
            size: 16,
            weight: weight,
            isItalic: italic
        )
        let metrics = try #require(CGProvider.fontForMetrics(for: .systemUI, weight: weight, isItalic: italic))
        #expect(result.faces.count == 2)
        #expect(CTFontCopyFamilyName(result.font) as String == family)
        #expect(CTFontCopyFamilyName(metrics) as String == family)
        #expect(CTFontGetSize(result.font).isApproximately(16, tolerance: 0.001))
        let traits = CTFontGetSymbolicTraits(result.font)
        #expect(traits.contains(.traitBold) == (weight == 700))
        #expect(traits.contains(.traitItalic) == italic)
        #expect(result.synthesis(for: result.font).isEmpty)
    }

    @Test
    func systemFamilyFaceFollowsWeightAndStyle() {
        #expect(postScriptName("Helvetica", weight: 400) == "Helvetica")
        #expect(postScriptName("Helvetica", weight: 700) == "Helvetica-Bold")
        #expect(postScriptName("Helvetica", weight: 300) == "Helvetica-Light")
        #expect(postScriptName("Helvetica", weight: 400, italic: true) == "Helvetica-Oblique")
        #expect(postScriptName("Helvetica", weight: 700, italic: true) == "Helvetica-BoldOblique")
    }

    @Test
    func postScriptNameIsUsedAsNamed() {
        #expect(postScriptName("Helvetica-Light", weight: 700) == "Helvetica-Light")
    }

    // SwiftDraw fork change. CSS Fonts 4 §5.1 requires caseless family matching.
    @Test(
        arguments: [
            ("heLVetiCa", "Helvetica-Bold"),
            ("aRiAl", "Arial-BoldMT"),
            ("helvetica neue", "HelveticaNeue-Bold"),
            ("TiMeS NeW RoMAN", "TimesNewRomanPS-BoldMT"),
            ("hElVeTiCa-LiGhT", "Helvetica-Light"),
        ]
    )
    func familyCaseDoesNotChangeFaceSelection(family: String, expected: String) {
        let font = CGProvider.createCTFont(for: [.name(family), .name("Courier")], size: 18, weight: 700)
        #expect(CTFontCopyPostScriptName(font) as String == expected)
    }

    @Test
    func unknownFamilyFallsBackToTimesWithWeight() {
        #if os(iOS)
        #expect(postScriptName("NoSuchFamily", weight: 700) == "TimesNewRomanPS-BoldMT")
        #else
        #expect(postScriptName("NoSuchFamily", weight: 700) == "Times-Bold")
        #endif
    }

    // CSS Fonts 4 §5.2 over the installed faces, not CoreText's nearest weight trait
    @Test(
        arguments: [
            (450, "HelveticaNeue-Medium"),  // 400–500: heavier up to 500 first
            (550, "HelveticaNeue-Bold"),  // above 500: heavier first, not the nearer Medium
            (650, "HelveticaNeue-Bold"),
            (350, "HelveticaNeue-Light"),  // below 400: lighter first
            (900, "HelveticaNeue-Bold"),  // nothing heavier of normal width: lighter, not CondensedBlack
        ] as [(Int, String)]
    )
    func systemFamilyFaceIsMatchedLikeCSS(weight: Int, expected: String) {
        #expect(postScriptName("Helvetica Neue", weight: weight) == expected)
    }

    @Test
    func systemFamilyFaceKeepsSlantBeforeWeight() {
        #expect(postScriptName("Helvetica Neue", weight: 550, italic: true) == "HelveticaNeue-BoldItalic")
        // Times has no light face: 300 has nothing lighter, so the regular
        #if os(iOS)
        #expect(postScriptName("Times", weight: 300) == "TimesNewRomanPSMT")
        #else
        #expect(postScriptName("Times", weight: 300) == "Times-Roman")
        #endif
    }

    #if os(iOS)
    // SwiftDraw fork change. A real second family prevents the default fallback from masking
    // a rejected first family. Verify the installed face and the absence of synthetic styling.
    @Test(
        arguments: [
            (400, false, "TimesNewRomanPSMT"),
            (400, true, "TimesNewRomanPS-ItalicMT"),
            (700, false, "TimesNewRomanPS-BoldMT"),
            (700, true, "TimesNewRomanPS-BoldItalicMT"),
        ] as [(Int, Bool, String)]
    )
    func timesAliasSelectsTheStyledFaceBeforeTheNextFamily(weight: Int, italic: Bool, expected: String) {
        let result = CGProvider.createFont(
            for: [.name("Times"), .name("Helvetica")],
            size: 18,
            weight: weight,
            isItalic: italic
        )
        #expect(CTFontCopyFamilyName(result.font) as String == "Times New Roman")
        #expect(CTFontCopyPostScriptName(result.font) as String == expected)
        let traits = CTFontGetSymbolicTraits(result.font)
        #expect(traits.contains(.traitBold) == (weight == 700))
        #expect(traits.contains(.traitItalic) == italic)
        #expect(result.synthesis(for: result.font).isEmpty)
    }

    @Test
    func unknownFamilyCannotDisplaceAnInstalledAlternative() {
        let face = CGProvider.createCTFont(for: [.name("NoSuchFamily"), .name("Arial")], size: 18, weight: 700)
        #expect(CTFontCopyPostScriptName(face) as String == "Arial-BoldMT")
    }
    #endif

    @Test
    func cssWeightInvertsCoreTextWeight() {
        for weight in [1, 100, 300, 400, 450, 500, 650, 700, 900, 1000] {
            #expect(CGProvider.cssWeight(for: CGProvider.coreTextWeight(for: weight)) == weight)
        }
    }

    @Test
    func coreTextWeightScale() {
        #expect(CGProvider.coreTextWeight(for: 400) == 0)
        #expect(CGProvider.coreTextWeight(for: 700) == 0.4)
        #expect(abs(CGProvider.coreTextWeight(for: 450) - 0.115) < 0.0001)
        #expect(CGProvider.coreTextWeight(for: 1) == -1)
        #expect(CGProvider.coreTextWeight(for: 1000) == 1)
    }
}
#endif
