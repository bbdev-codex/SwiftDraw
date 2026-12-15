// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeFontCascadeTests {
    private func document(_ styles: String = "") throws -> DOM.SVG {
        try DOM.SVG.parse(xml: #"<svg width="80" height="40"><style>\#(styles)</style></svg>"#)
    }

    @Test
    func caselessFamilyLookupRetainsDocumentOrderAndWeight() throws {
        let svg = try document(
            """
            @font-face {font-family:'Straße'; src:url(data:font/ttf;base64,AQ==)}
            @font-face {font-family:'STRASSE'; src:url(data:font/ttf;base64,Ag==)}
            @font-face {font-family:'Strasse'; src:url(data:font/ttf;base64,Aw==); font-weight:700}
            """
        )
        let builder = LayerTree.Builder(svg: svg)
        #expect(builder.makeFonts(faceName: "StRaSSe") == [.truetype(Data([1])), .truetype(Data([2]))])
        #expect(builder.makeFonts(faceName: "Straße", weight: 700) == [.truetype(Data([3]))])
    }

    @Test
    func familyNamesRetainTheirOriginalUnicodeNormalization() throws {
        let svg = try document(
            """
            @font-face {font-family:'CAFÉ'; src:url(data:font/ttf;base64,BA==)}
            @font-face {font-family:'CAFE\u{301}'; src:url(data:font/ttf;base64,BQ==)}
            """
        )
        let builder = LayerTree.Builder(svg: svg)
        #expect(builder.makeFonts(faceName: "café") == [.truetype(Data([4]))])
        #expect(builder.makeFonts(faceName: "cafe\u{301}") == [.truetype(Data([5]))])
    }

    @Test
    func quotedGenericCanSelectAnEmbeddedFont() throws {
        let svg = try document("@font-face {font-family:'serif'; src:url(data:font/ttf;base64,Bg==)}")
        let builder = LayerTree.Builder(svg: svg)
        #expect(builder.makeFonts(with: .name("SERIF")) == [.truetype(Data([6]))])
        #expect(builder.makeFonts(with: .keyword(.serif)) == [.name("Times")])
    }

    @Test
    func systemUIAndTheEmbeddedFamilyOfThatNameKeepTheirPlaces() throws {
        let svg = try document("@font-face {font-family:'system-ui'; src:url(data:font/ttf;base64,Bg==)}")
        let builder = LayerTree.Builder(svg: svg)
        var state = LayerTree.Builder.State()
        state.fontFamily = [.name("Missing"), .keyword(.systemUI), .name("SYSTEM-UI"), .keyword(.serif)]
        #expect(
            builder.makeTextAttributes(with: state).font == [
                .name("Missing"), .systemUI, .truetype(Data([6])), .name("Times"),
            ]
        )
    }

    private func checkBudget(_ operation: () -> Void) {
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4096
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            try SVGExecution.run(limits: limits, operation)
        }
    }

    @Test
    func inheritedListsSpendWorkAtEachExpansion() throws {
        let builder = LayerTree.Builder(svg: try document())
        var state = LayerTree.Builder.State()
        state.fontFamily = (1...8).map { .name("Face \($0)") }
        #expect(builder.makeTextAttributes(with: state).font.count == 8)
        checkBudget {
            for _ in 0..<12 { _ = builder.makeTextAttributes(with: state) }
        }
    }

    @Test
    func longFamilyNameSpendsWorkBeforeMatching() throws {
        let builder = LayerTree.Builder(svg: try document())
        var state = LayerTree.Builder.State()
        state.fontFamily = [.name(String(repeating: "F", count: 8192))]
        checkBudget { _ = builder.makeTextAttributes(with: state) }
    }

    @Test
    func repeatedFacesForOneFamilyShareTheLimit() throws {
        let face = "@font-face {font-family:'F'; src:url(data:font/ttf;base64,AA==)}"
        let builder = LayerTree.Builder(svg: try document(String(repeating: face, count: 80)))
        #expect(builder.makeFonts(faceName: "F").count == 80)
        checkBudget { _ = builder.makeFonts(faceName: "F") }
    }

    #if canImport(CoreText)
    @Test
    func repeatedNativeCascadeCreationSpendsWorkEvenWithDecodedData() {
        let fonts = Array(repeating: LayerTree.TextAttributes.Font.truetype(Data([0])), count: 2)
        checkBudget {
            for _ in 0..<24 { _ = CGProvider.createFont(for: fonts, size: 13) }
        }
    }
    #endif
}
