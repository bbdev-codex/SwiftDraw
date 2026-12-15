// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

@testable import SwiftDrawDOM
import Testing

struct ParserFontFaceUnicodeRangeTests {
    private func face(_ descriptors: String) throws -> DOM.FontFace {
        let sheet = try XMLParser().parseStyleSheetElement(
            "@font-face { font-family: Test; \(descriptors) src: local(Helvetica); }"
        )
        return try #require(sheet.fonts.first)
    }

    @Test
    func spaceEligibilityUsesTheWholeList() throws {
        let font = try face(
            """
            UNICODE-RANGE: U+1F600-1f64F, /* emoji */
              u+0020, U+41-5A, U+10????;
            """
        )
        #expect(font.unicodeRange.contains(" "))
        #expect(font.unicodeRange.contains("Z"))
        #expect(!font.unicodeRange.contains("a"))
        #expect(font.unicodeRange.contains("😀"))
        #expect(!font.unicodeRange.contains("\u{1F650}"))
        let last = try #require(Unicode.Scalar(UInt32(0x10FFFF)))
        #expect(font.unicodeRange.contains(last))
    }

    @Test
    func overlappingAndAdjacentRangesNormalizeInCodepointOrder() throws {
        let font = try face("unicode-range: U+005A, U+50-61, U+4?, U+39-3F, U+39, U+62-62;")
        #expect(font.unicodeRange.intervals == [0x39...0x62])
        #expect(!font.unicodeRange.contains(" "))
        #expect(!font.unicodeRange.contains("8"))
        #expect(font.unicodeRange.contains("9"))
        #expect(font.unicodeRange.contains("b"))
        #expect(!font.unicodeRange.contains("c"))
    }

    @Test
    func aFiveDigitWildcardStopsBelowTheLastUnicodePlane() throws {
        let font = try face("unicode-range: U+?????, U+10FFFF;")
        #expect(font.unicodeRange.intervals == [0...0xFFFFF, 0x10FFFF...0x10FFFF])
        #expect(!font.unicodeRange.contains("\u{100000}"))
    }

    @Test(arguments: ["U+?", "U+0?", "u+0-F", "U+000000-00000f"])
    func aLeadingWildcardCanOmitZero(_ text: String) throws {
        let font = try face("unicode-range: \(text);")
        #expect(font.unicodeRange.intervals == [0...15])
    }

    @Test(
        arguments: [
            "", "u+", "00-20", "U+20, ", ",U+20", "U+20,,U+21", "U+21-20", "U+20-", "U+1-2?",
            "U+?0", "U+?0?", "U+1?-3F", "U+??????", "U+11????", "U+110000", "U+0-110000",
            "U+0000000", "U+0-0000000", "U+00 20", "U+20 -21", "u +20", "U+２０", "U+20,garbage",
            "U+41 !important", "U+3F-?", "U+41,\u{00A0}U+42",
            "\u{00A0}U+41", "\u{2003}U+42", "U+41\u{00A0}", "U+41,\u{2003}U+42",
        ]
    )
    func anInvalidDeclarationPreservesTheFaceAndEarlierValidRanges(_ text: String) throws {
        let initial = try face("unicode-range: \(text);")
        #expect(initial.unicodeRange == .all)
        let previous = try face("unicode-range: U+41; Unicode-Range: \(text);")
        #expect(previous.unicodeRange.intervals == [65...65])
    }

    @Test
    func lastValidDescriptorWinsAndAnAbsentDescriptorIsUnrestricted() throws {
        #expect(try face("").unicodeRange == .all)
        #expect(try face("unicode-range: U+0-0FFFF, U+10000-10FFFF;").unicodeRange.isUnrestricted)
        #expect(try !face("unicode-range: U+0-0FFFF, U+10001-10FFFF;").unicodeRange.isUnrestricted)
        let font = try face("unicode-range: u+42; unicode-range: u+20,\tU+10ffff;")
        #expect(font.unicodeRange.intervals == [32...32, 0x10FFFF...0x10FFFF])
    }

    @Test
    func permitsSurrogateCodepointsButNeverMatchesThemToOtherScalars() throws {
        let font = try face("unicode-range: U+D800-DFFF;")
        #expect(font.unicodeRange.intervals == [0xD800...0xDFFF])
        #expect(!font.unicodeRange.contains("😀"))
    }

    @Test
    func acceptsCSSWhitespaceAroundCommasAndTheList() throws {
        let font = try face("unicode-range: \r\n\t\u{000C}U+41 \n, \tU+42\r\n;")
        #expect(font.unicodeRange.intervals == [65...66])
    }

    @Test
    func repeatedEmptyDescriptorsStillSpendWork() {
        let descriptors = String(repeating: "unicode-range:;", count: 256)
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 4096
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 4096)) {
            try SVGResourceBudget.run(configuration: limits) {
                try face(descriptors)
            }
        }
    }

    @Test
    func repeatedIntervalsSpendWorkBeforeNormalization() {
        let text = String(repeating: "U+2?,", count: 40) + "U+2?"
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 1024
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 1024)) {
            try SVGResourceBudget.run(configuration: limits) {
                DOM.FontFace.UnicodeRange(text)
            }
        }
    }
}
