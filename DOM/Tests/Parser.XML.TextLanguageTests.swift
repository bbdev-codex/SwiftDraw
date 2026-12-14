// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Testing
@testable import SwiftDrawDOM

struct ParserXMLTextLanguageTests {
    @Test(
        arguments: [
            ([:], nil), (["lang": "ja"], "ja"), (["xml:lang": "zh-Hant"], "zh-Hant"),
            (["lang": "ja", "xml:lang": ""], ""), (["lang": "ja", "xml:lang": "ko"], "ko"),
            (["lang": "de-CH-1901"], "de-CH-1901"), (["lang": "x-private"], "x-private"),
            (["lang": "a--b"], ""), (["lang": "ja_JP"], ""), (["lang": "en-"], ""),
            (["lang": "ja-日本"], ""), (["lang": "2345"], ""), (["lang": "en-abcdefghi"], ""),
            (["lang": "ja" + String(repeating: "-abcde", count: 43)], ""),
        ] as [([String: String], String?)]
    )
    func languageTagInput(_ attributes: [String: String], _ expected: String?) {
        #expect(XMLParser.language(in: attributes) == expected)
    }

    @Test
    func onlyElementAttributesDeclareLanguage() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="80" height="60" xml:lang="ja">
                  <style>text { lang: en !important }</style>
                  <text lang="zh-Hant" style="lang:fr">骨</text>
                  <text style="lang:de">刃</text>
                </svg>
                """
        )
        #expect(svg.attributes.language == "ja")
        let languages = svg.childElements.map { DOM.presentationAttributes(for: $0, styles: svg.styles).language }
        #expect(languages == ["zh-Hant", nil])
    }
}
