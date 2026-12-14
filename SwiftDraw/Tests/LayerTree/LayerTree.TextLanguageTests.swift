// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw
#if canImport(CoreText)
import CoreText
#endif

struct LayerTreeTextLanguageTests {
    @Test
    func inlineLanguageChangesEndWithTheirElementAndAnEmptyTagResetsInheritance() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="200" height="120" xml:lang="ja">
                  <text>骨<tspan lang="zh-Hant">骨<a xml:lang="">骨</a>骨</tspan>骨</text>
                </svg>
                """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        let state = builder.createState(for: text, inheriting: root)
        let items = builder.makeTextCharacters(for: text, with: state)
        #expect(items.map(\.state.language) == ["ja", "zh-Hant", nil, "zh-Hant", "ja"])
        #expect(items.map { builder.makeTextAttributes(with: $0.state).language } == items.map(\.state.language))
    }

    #if canImport(CoreText)
    @Test(arguments: ["ja", "zh-Hant", "zh-Hans", "ko"], [false, true])
    func hanGraphemesUseTheLocalFormsChosenByCoreText(_ language: String, _ vertical: Bool) throws {
        let text = "骨"
        let attributes = LayerTree.TextAttributes(
            color: .black,
            font: [.name("Helvetica")],
            size: 28,
            anchor: .start,
            baseline: .auto,
            language: language
        )
        let font = CGProvider.createCTFont(for: attributes)
        let options: [CFString: Any] = [
            kCTFontAttributeName: font, kCTLanguageAttributeName: language, kCTVerticalFormsAttributeName: vertical,
        ]
        let line = CTLineCreateWithAttributedString(
            CFAttributedStringCreate(nil, text as CFString, options as CFDictionary)!
        )
        let expected = try #require(CTLineGetGlyphRuns(line) as? [CTRun])
        let run = try #require(expected.first)
        let face = text.resolveRunFont(attributes: CTRunGetAttributes(run) as NSDictionary, fallback: font)
        var glyph: CGGlyph = 0
        CTRunGetGlyphs(run, .init(location: 0, length: 1), &glyph)
        let shaped = LayerTree.Builder.makeShapedText(text, with: attributes, verticalForms: vertical)
        #expect(shaped.first?.fontName == CTFontCopyPostScriptName(face) as String)
        #expect(shaped.first?.glyphs.first?.glyph == glyph)

        if !vertical {
            var position = CGPoint.zero
            CTRunGetPositions(run, .init(location: 0, length: 1), &position)
            var transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: -position.y)
            let expected = try #require(CTFontCreatePathForGlyph(face, glyph, &transform))
            let actual = try #require(CGProvider().createPath(from: text, at: .zero, with: attributes))
            #expect(actual == expected)
        }
    }
    #endif
}
