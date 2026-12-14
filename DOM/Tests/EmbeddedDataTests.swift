// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

struct EmbeddedDataTests {
    @Test
    func percentEncodedSVGPreservesTextAndFragmentColors() throws {
        let url = try #require(
            URL(maybeData: "DATA:image/SVG+XML;charset=utf-8,%3Ctext%3EA + b %23%F0%9F%8D%8F%3C/text%3E#icon")
        )
        let decoded = try #require(url.decodedData)
        #expect(decoded.mimeType == "image/svg+xml")
        #expect(String(decoding: decoded.data, as: UTF8.self) == "<text>A + b #🍏</text>")
    }

    @Test
    func inferSVGWhenTheMediaTypeIsMissing() throws {
        let bytes = Data("\u{feff} <svg/>".utf8)
        let payload = bytes.base64EncodedString().replacingOccurrences(of: "=", with: "%3D")
        let url = try #require(URL(maybeData: "data:;base64,\r\n \(payload)"))
        let decoded = try #require(url.decodedData)
        #expect(decoded.mimeType == "image/svg+xml")
        #expect(decoded.data == bytes)
    }

    @Test
    func rejectsNonImagesAndInvalidPayloads() {
        for address in [
            "https://example.invalid/data:image/svg+xml,%3Csvg/%3E", "data:text/plain,hello",
            "data:image/svg+xml,%ff", "data:image/svg+xml;base64,====", "data:;base64,SGVsbG8=",
            "data:image/svg+xml,", "data:image/svg+xml;base64,!!!!",
        ] {
            #expect(URL(maybeData: address)?.decodedData == nil)
        }
    }
}
