// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDraw
import Testing

struct SVGGeneratorMediaTests {
    @Test(arguments: [false, true])
    func generatedCodeAndAllSymbolVariantsMatchTheChosenSheet(_ printMedia: Bool) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).svg")
        defer { try? FileManager.default.removeItem(at: url) }

        func generate(_ sheet: String, _ options: SVG.Options) throws -> (file: String, data: String, symbols: String) {
            let source = """
                <svg width="24" height="24">
                  <style>\(sheet)</style>
                  <path id="box" d="M1 1L20 1L20 20L1 20Z"/>
                  <path id="triangle" d="M1 1L20 1L1 20Z"/>
                </svg>
                """
            let data = Data(source.utf8)
            try data.write(to: url)
            let fileCode = try CGTextRenderer.render(fileURL: url, options: options, api: .uiKit, precision: 3)
            let dataCode = try CGTextRenderer.render(data: data, options: options, api: .uiKit, precision: 3)
            let renderer = SFSymbolRenderer(
                size: .small,
                options: options,
                insets: .init(),
                insetsUltralight: .init(),
                insetsBlack: .init(),
                precision: 3,
                isLegacyInsets: false
            )
            let symbols = try renderer.render(regular: url, ultralight: url, black: url)
            return (fileCode, dataCode, symbols)
        }

        let screen = "#box { display:none } #triangle { fill:blue }"
        let paper = "#triangle { display:none } #box { fill:red }"
        let rules = "@media screen { \(screen) } @media print { \(paper) }"
        let actual = try generate(rules, printMedia ? .printMedia : .default)
        let expected = try generate(printMedia ? paper : screen, .default)
        #expect(expected.data.contains(printMedia ? "[1, 0, 0, 1]" : "[0, 0, 1, 1]"))
        #expect(!expected.symbols.isEmpty)
        #expect(actual.file == expected.file)
        #expect(actual.data == expected.data)
        #expect(actual.symbols == expected.symbols)
    }
}
