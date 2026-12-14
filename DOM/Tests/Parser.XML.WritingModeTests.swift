// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing
@testable import SwiftDrawDOM

struct ParserXMLWritingModeTests {
    @Test(
        arguments: [
            ("horizontal-tb", .horizontal), ("lr", .horizontal), ("lr-tb", .horizontal),
            ("rl", .horizontal), ("rl-tb", .horizontal), ("tb", .verticalRL), ("tb-rl", .verticalRL),
            ("vertical-rl", .verticalRL), ("vertical-lr", .verticalLR), ("VERTICAL-LR !important", .verticalLR),
            ("invalid", nil),
        ] as [(String, DOM.WritingMode?)]
    )
    func writingModesAndLegacySVGValues(_ css: String, _ mode: DOM.WritingMode?) {
        #expect(DOM.WritingMode(css: css) == mode)
    }

    @Test(
        arguments: [
            ("auto", .mixed), ("0", .upright), ("0deg", .upright), ("90", .sideways), ("90DEG", .sideways),
            ("45", nil), ("-90deg", nil), ("upright", nil),
        ] as [(String, DOM.TextOrientation?)]
    )
    func legacyOrientationAcceptsOnlyTheMappedValues(_ value: String, _ orientation: DOM.TextOrientation?) {
        #expect(DOM.TextOrientation(legacy: value) == orientation)
    }

    @Test(
        arguments: [
            ("text-orientation:upright; glyph-orientation-vertical:90", .sideways),
            ("glyph-orientation-vertical:90; text-orientation:upright", .upright),
            ("glyph-orientation-vertical:auto !important; text-orientation:sideways", .mixed),
            ("text-orientation:sideways-right; glyph-orientation-vertical:45", .sideways),
        ] as [(String, DOM.TextOrientation)]
    )
    func orientationAliasesRespectTheCascade(_ style: String, _ orientation: DOM.TextOrientation) throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="120" height="220">
                  <style>text { writing-mode:vertical-rl; text-orientation:mixed }</style>
                  <text writing-mode="rl" glyph-orientation-vertical="90" style="\(style)">日本</text>
                </svg>
                """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let merged = DOM.presentationAttributes(for: text, styles: svg.styles)
        #expect(merged.writingMode == .verticalRL)
        #expect(merged.textOrientation == orientation)
        #expect(merged.direction == nil)
    }
}
