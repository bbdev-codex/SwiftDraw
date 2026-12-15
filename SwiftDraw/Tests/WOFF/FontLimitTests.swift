// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw
@testable import SwiftDrawWOFF

struct FontLimitTests {
    private func fontSource(_ bytes: Data, mime: String) throws -> DOM.FontFace.Source {
        let url = try #require(URL(maybeData: "data:\(mime);base64,\(bytes.base64EncodedString())"))
        return .url(url: url, format: nil)
    }

    @Test
    func repeatedRunsDoNotRedecodeTheSameFont() throws {
        let bytes = Data([0, 1, 2, 3])
        let source = try fontSource(bytes, mime: "font/ttf")
        var limits = SVG.Limits.untrusted
        limits.maxEmbeddedBytes = bytes.count
        limits.maxFontBytes = bytes.count
        try SVGExecution.run(limits: limits) {
            let builder = LayerTree.Builder(svg: DOM.SVG(width: 16, height: 16))
            let first = try builder.makeFont(for: source)
            let second = try builder.makeFont(for: source)
            #expect(first == .truetype(bytes))
            #expect(first == second)
        }
    }

    @Test
    func accountsForLargeFormatHintsBeforeUsingTheSourceAsACacheKey() throws {
        let url = try #require(URL(maybeData: "data:font/ttf;base64,AQ=="))
        let source = DOM.FontFace.Source.url(url: url, format: String(repeating: "w", count: 8192))
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4096
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            try SVGExecution.run(limits: limits) {
                _ = try? LayerTree.Builder(svg: DOM.SVG(width: 10, height: 10)).makeFont(for: source)
            }
        }
    }

    @Test
    func repeatedSelectionsDoNotRehashLargeSourcesOrTheirHints() throws {
        let format = String(repeating: "w", count: 8192)
        let base64 = Data(repeating: 1, count: 12000).base64EncodedString()
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="100" height="100"><style>
                  @font-face {font-family: Cache; src: url(data:font/ttf;base64,\(base64)) format('\(format)')}
                </style></svg>
                """
        )
        let builder = LayerTree.Builder(svg: svg)
        let first = builder.makeFonts(faceName: "Cache")
        #expect(first == [.truetype(Data(repeating: 1, count: 12000))])
        var limits = SVG.Limits.untrusted
        limits.maxWork = 4096
        limits.maxFontBytes = 0
        try SVGExecution.run(limits: limits) {
            for _ in 0..<8 { #expect(builder.makeFonts(faceName: "Cache") == first) }
        }
    }

    @Test
    func uncompressedDataCountsTowardsTheFontLimit() throws {
        let source = try fontSource(Data([0, 1, 2, 3]), mime: "font/otf")
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 3
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 3)) {
            try SVGExecution.run(limits: limits) {
                _ = try? LayerTree.Builder(svg: DOM.SVG(width: 16, height: 16)).makeFont(for: source)
            }
        }
    }

    @Test
    func glyphStreamsCannotReadEachOthersBytes() throws {
        var reader = StreamReader(data: Data([0, 1, 2, 3]), offset: 0, end: 2)
        #expect(try reader.readUInt16BE() == 1)
        #expect(throws: GlyfTransformError.invalidData) { _ = try reader.readUInt8() }
        #expect(throws: GlyfTransformError.invalidData) { _ = try reader.readBytes(1) }
    }

    @Test
    func validatesGlyphStreamSizesBeforeSlicing() throws {
        // One empty glyph. Its contour count occupies two bytes, and its bbox bitmap four bytes.
        var bytes = Data(count: 42)
        bytes[5] = 1
        bytes[11] = 2
        bytes[31] = 4
        let tables = try GlyfTransform.reconstruct(from: bytes)
        #expect(tables.glyf.isEmpty)
        #expect(tables.loca == Data(count: 4))
        bytes.removeLast()
        #expect(throws: GlyfTransformError.invalidHeader) { _ = try GlyfTransform.reconstruct(from: bytes) }
    }

    #if canImport(Compression)
    @Test(arguments: [
        "Inter-Regular", "EBGaramond-Regular", "SourceCodePro-Regular", "VT323-Regular",
        "PlaywriteUSTradGuides-Regular", "Silkscreen-Regular", "Lato-Regular", "Roboto-Medium-Latin",
        "Barrio-Regular", "Roboto-Regular",
    ])
    func decodesTheOfflineWOFF2Corpus(name: String) throws {
        let bytes = try Data(contentsOf: Bundle.test.url(forResource: "\(name).woff2"))
        var reserved = 0
        let font = try WOFFDecoder.decodeWOFF2(bytes) { reserved += $0 }
        #expect(!font.isEmpty)
        #expect(reserved >= font.count)
    }

    @Test(arguments: ["woff", "woff2"])
    func checksUncompressedSizeEvenWithAnIncorrectMIMEType(format: String) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.\(format)"))
        let source = try fontSource(data, mime: "font/truetype")
        var limits = SVG.Limits.untrusted
        limits.maxFontBytes = 32
        #expect(throws: SVG.LimitError(resource: .fontBytes, limit: 32)) {
            try SVGExecution.run(limits: limits) {
                let builder = LayerTree.Builder(svg: DOM.SVG(width: 10, height: 10))
                _ = try? builder.makeFont(for: source)
            }
        }
    }

    @Test
    func woff2UsesTheDirectoryRatherThanTheAdvisorySize() throws {
        var data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.woff2"))
        let expected = try WOFFDecoder.decodeWOFF2(data)
        data.replaceSubrange(16..<20, with: [0, 0, 0, 0])
        let decoded = try WOFFDecoder.decodeWOFF2(data)
        #expect(decoded == expected)
    }

    @Test(arguments: ["woff", "woff2"])
    func rejectsTruncatedContainers(format: String) throws {
        var bytes = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.\(format)"))
        bytes.removeLast()
        if format == "woff" {
            #expect(throws: WOFFError.invalidHeader) { _ = try WOFFDecoder.decodeWOFF(bytes) }
        } else {
            #expect(throws: WOFF2Error.invalidHeader) { _ = try WOFFDecoder.decodeWOFF2(bytes) }
        }
    }
    #endif
}
