// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(zlib)
import Foundation
import Testing
@testable import SwiftDrawDOM

struct SVGZTests {
    // Offline fixtures produced with gzip.compress(xml.encode(), mtime=0).
    private let packed = """
        H4sIAAAAAAAC/7MpLktXKM9MKcmwVTc0MFBXyEjNTM8osVU3M1C3sylKTS7BJauQlpmTY6uelFOaqq5vZ6MPNMgOAL
        A2wgROAAAA
        """
    private let plain = "<svg width='100' height='60'><rect width='100' height='60' fill='blue'/></svg>"

    private func unpack(_ encoded: String) throws -> Data {
        try #require(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters))
    }

    @Test
    func exactSharedAllowanceIncludesBothRepresentations() throws {
        let compressed = try unpack(packed)
        var limits = SVGResourceLimits.untrusted
        limits.maxInputBytes = compressed.count + plain.utf8.count
        let bytes = try SVGResourceBudget.run(configuration: limits) { try XML.xmlBytes(compressed) }
        #expect(bytes == Data(plain.utf8))
        limits.maxInputBytes -= 1
        let error = SVGResourceLimitError(resource: .inputBytes, limit: limits.maxInputBytes)
        #expect(throws: error) {
            _ = try SVGResourceBudget.run(configuration: limits) { try XML.SAXParser.parse(data: compressed) }
        }
    }

    @Test
    func compressedWhitespaceStopsAtTheByteCeiling() throws {
        let compressed = try unpack(
            """
            H4sIAAAAAAAC/+3BoRWAIBQAwFVoP1oMBmAafUCGh+u7huHu8twtveNevcQVqT+j9VXijJoAAAAAAAAAAAAAAAAAAA
            AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAfiYfc7f6AYvZJ/eA6gAA
            """
        )
        var limits = SVGResourceLimits.untrusted
        limits.maxInputBytes = 20_000
        #expect(throws: SVGResourceLimitError(resource: .inputBytes, limit: 20_000)) {
            _ = try SVGResourceBudget.run(configuration: limits) { try XML.SAXParser.parse(data: compressed) }
        }
        let element = try XML.SAXParser.parse(data: compressed)
        #expect(element.attributes["width"] == "8")
    }

    @Test
    func rejectsTruncationIncorrectChecksumsAndTrailingBytes() throws {
        let original = try unpack(packed)
        var crc = original
        crc[crc.count - 8] ^= 1
        var forged = original
        forged[forged.count - 1] = 255
        for bad in [original.dropLast(), crc, forged, original + Data([0]), original + original, original.prefix(2)] {
            #expect(throws: SwiftDrawDOM.XMLParser.Error.self) {
                _ = try XML.SAXParser.parse(data: bad)
            }
        }
    }

    @Test
    func rejectsCompressedInternalDTD() throws {
        let input = try unpack(
            """
            H4sIAAAAAAAC/7NRdPF3DokMcFUoLktXiLZRdPUL8QyJVChOzC3ISVVQSq0AM5TsYu1sQCrKM1NKMmyVDJUUMlIz0z
            NKQEw7NYhqaxt9oBI7AGYvLcZTAAAA
            """
        )
        #expect(throws: SwiftDrawDOM.XMLParser.Error.self) { _ = try XML.SAXParser.parse(data: input) }
    }
}
#endif
