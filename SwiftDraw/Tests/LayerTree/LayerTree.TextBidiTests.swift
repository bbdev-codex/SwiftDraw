// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeTextBidiTests {
    typealias Builder = LayerTree.Builder

    private func layout(_ body: String) throws -> (Builder, DOM.Text, Builder.State) {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="400" height="200" font-size="22" font-family="Helvetica">
                  \(body)
                </svg>
                """
        )
        let builder = Builder(svg: svg)
        let root = builder.createState(for: svg, inheriting: .init())
        let text = try #require(svg.childElements.first as? DOM.Text)
        return (builder, text, builder.createState(for: text, inheriting: root))
    }

    @Test
    func inlineContextEndsAtItsClosingTag() throws {
        let (builder, text, state) = try layout(
            """
            <text>A<tspan unicode-bidi="bidi-override" direction="rtl">B<tspan fill="red">C</tspan></tspan>D</text>
            """
        )
        let items = builder.makeTextCharacters(for: text, with: state)
        #expect(items.map(\.state.unicodeBidi) == [.normal, .override, .override, .normal])
        #expect(items.map(\.state.direction) == [.ltr, .rtl, .rtl, .ltr])
    }

    #if canImport(CoreText)
    @Test(
        arguments: [
            ("", true), ("direction='ltr'", true), ("direction='rtl'", false),
            ("unicode-bidi='plaintext'", false),
        ] as [(String, Bool)]
    )
    func onlyPlaintextInfersBaseDirectionFromTheFirstStrongLetter(_ style: String, _ hebrewFirst: Bool) throws {
        let (builder, _, state) = try layout("<text \(style)>אב xy</text>")
        let runs = Builder.makeShapedText("אב xy", with: builder.makeTextAttributes(with: state))
        let indices = runs.flatMap(\.glyphs).map(\.index)
        let hebrew = try #require(indices.firstIndex(of: 0))
        let latin = try #require(indices.firstIndex(of: 3))
        let secondHebrew = try #require(indices.firstIndex(of: 1))
        let secondLatin = try #require(indices.firstIndex(of: 4))
        #expect((hebrew < latin) == hebrewFirst)
        #expect(secondHebrew < hebrew)
        #expect(secondLatin > latin)
    }

    @Test(arguments: ["bidi-override", "isolate-override"])
    func rightToLeftOverrideReversesLatinGlyphOrder(_ mode: String) throws {
        let (builder, _, state) = try layout("<text direction='rtl' unicode-bidi='\(mode)'>ABC</text>")
        let runs = Builder.makeShapedText("ABC", with: builder.makeTextAttributes(with: state))
        #expect(runs.flatMap(\.glyphs).map(\.index) == [2, 1, 0])
    }
    #endif
}
