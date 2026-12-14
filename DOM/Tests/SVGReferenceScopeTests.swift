// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

struct SVGReferenceScopeTests {
    @Test(arguments: [
        "other.svg#item", "/images/other.svg#item", "?view=2#item",
        "https://example.invalid/icons.svg#item", "//example.invalid/icons.svg#item",
        "file:///unavailable.svg#item", "data:image/svg+xml;base64,PHN2Zy8+#item",
    ])
    func externalFragmentsDoNotAliasLocalDefinitions(_ value: String) throws {
        let url = try #require(URL(string: value))
        // Generic URL parsing remains available to callers. Only local SVG lookup is restricted.
        #expect(url.fragment == "item")
        #expect(url.fragmentID == nil)
    }

    @Test
    func localFragmentsStillResolve() throws {
        let url = try #require(URL(string: "#item"))
        #expect(url.fragmentID == "item")
        #expect(URL(string: "#")?.fragmentID == nil)
    }
}
