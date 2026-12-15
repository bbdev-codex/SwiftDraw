// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import struct Foundation.Data
@testable import SwiftDrawDOM
import Testing

struct ParserFontFamilyTests {
    @Test
    func genericFamiliesAreCaselessUnlessQuoted() throws {
        let families = try XMLParser.ValueParser().parseFontFamily(
            #"'sans-serif', sAns-Serif, "SERIF", SERIF, "MonoSpace", MONOSPACE, CuRSive, FaNTaSy"#
        )
        #expect(
            families == [
                .name("sans-serif"), .keyword(.sansSerif), .name("SERIF"), .keyword(.serif),
                .name("MonoSpace"), .keyword(.monospace), .keyword(.cursive), .keyword(.fantasy),
            ]
        )
    }

    @Test
    func onlyUnquotedSystemUIIsGeneric() throws {
        let list = try XMLParser.ValueParser().parseFontFamily(#"SyStEm-UI, "system-ui", 'SYSTEM-UI', serif"#)
        #expect(list == [.keyword(.systemUI), .name("system-ui"), .name("SYSTEM-UI"), .keyword(.serif)])
    }

    @Test
    func commasInAQuotedNameDoNotSpendExtraFamilySlots() throws {
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 2048
        let name = String(repeating: "A,", count: 48) + "B"
        let value = try SVGResourceBudget.run(configuration: limits) {
            try XMLParser.ValueParser().parseFontFamily("'\(name)', sans-serif")
        }
        #expect(value == [.name(name), .keyword(.sansSerif)])
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 2048)) {
            try SVGResourceBudget.run(configuration: limits) {
                try XMLParser.ValueParser().parseFontFamily(name)
            }
        }
    }

    @Test
    func tolerantParsingStillPropagatesAnExhaustedFamilyBudget() {
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 4096
        let names = String(repeating: "A,", count: 80) + "B"
        let xml = #"<svg width="80" height="40"><text font-family="\#(names)">Ink</text></svg>"#
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 4096)) {
            try SVGResourceBudget.run(configuration: limits) {
                try DOM.SVG.parse(data: Data(xml.utf8), options: [.skipInvalidAttributes])
            }
        }
    }
}
