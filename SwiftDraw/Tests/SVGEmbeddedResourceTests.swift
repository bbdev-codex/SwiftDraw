// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct SVGEmbeddedResourceTests {
    @Test(arguments: [
        "https://example.invalid/data:image/png;base64,AA==",
        "file:///data:image/png;base64,AA==",
        "data:image/png;unrecognized-base64,AA==",
        "data:image/png;base64,AA",
    ])
    func requiresDataURLWithAnExactBase64Encoding(string: String) throws {
        let url = try #require(URL(maybeData: string))
        #expect(url.decodedData == nil)
    }

    @Test
    func chargesDecodedByteCountIncludingPaddingAndIgnoresASCIIWhitespace() throws {
        let url = try #require(URL(maybeData: "DATA:IMAGE/PNG;charset=utf-8;BASE64, A\r\n A == "))
        var limits = SVG.Limits.untrusted
        limits.maxEmbeddedBytes = 1
        try SVGExecution.run(limits: limits) {
            let decoded = try #require(url.decodedData)
            #expect(decoded.mimeType == "image/png")
            #expect(decoded.data == Data([0]))
        }
        #expect(throws: SVG.LimitError(resource: .embeddedBytes, limit: 1)) {
            try SVGExecution.run(limits: limits) {
                _ = url.decodedData
                _ = url.decodedData
            }
        }
    }

    @Test
    func chargesBeforeBase64Decode() throws {
        let url = try #require(URL(maybeData: "data:image/png;base64,////"))
        var limits = SVG.Limits.untrusted
        limits.maxEmbeddedBytes = 2
        #expect(throws: SVG.LimitError(resource: .embeddedBytes, limit: 2)) {
            try SVGExecution.run(limits: limits) {
                #expect(url.decodedData == nil)
            }
        }
    }
}

#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO

struct SVGRasterLimitsTests {
    private func png(width: Int, height: Int) throws -> Data {
        let ctx = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let image = try #require(ctx.makeImage())
        let data = NSMutableData()
        let writer = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)
        )
        CGImageDestinationAddImage(writer, image, nil)
        try #require(CGImageDestinationFinalize(writer))
        return data as Data
    }

    @Test
    func checksFirstFramePixelsBeforeDecoding() throws {
        let png = try png(width: 20, height: 20)
        var limits = SVG.Limits.untrusted
        limits.maxImagePixels = 399
        #expect(throws: SVG.LimitError(resource: .imagePixels, limit: 399)) {
            try SVGExecution.run(limits: limits) {
                #expect(LayerTree.Image.Bitmap.png(png).makeCGImage() == nil)
            }
        }
        limits.maxImagePixels = 400
        let image = try SVGExecution.run(limits: limits) {
            try #require(LayerTree.Image.Bitmap.png(png).makeCGImage())
        }
        #expect(image.width == 20)
        #expect(image.height == 20)
    }

    @Test
    func includesRowAlignmentInTheByteCeiling() throws {
        let png = try png(width: 1, height: 10)
        var limits = SVG.Limits.untrusted
        limits.maxDecodedImageBytes = 100
        #expect(throws: SVG.LimitError(resource: .imageBytes, limit: 100)) {
            try SVGExecution.run(limits: limits) {
                #expect(LayerTree.Image.Bitmap.png(png).makeCGImage() == nil)
            }
        }
    }

    @Test
    func rejectsMislabeledImageAndDocumentContainers() throws {
        let data = try png(width: 1, height: 1)
        #expect(LayerTree.Image.Bitmap.jpeg(data).makeCGImage() == nil)
        #expect(LayerTree.Image.Bitmap.png(Data("<svg/>".utf8)).makeCGImage() == nil)
        #expect(LayerTree.Image.Bitmap.png(Data("%PDF-1.7".utf8)).makeCGImage() == nil)
    }

    @Test
    func sameImageAtTwoLocationsIsDecodedOnce() throws {
        let base64 = try png(width: 4, height: 4).base64EncodedString()
        let xml = """
            <svg width="16" height="8">
                <image width="4" height="4" href="data:image/png;base64,\(base64)" />
                <image x="8" width="6" height="6" href="data:image/png;base64,\(base64)" />
            </svg>
            """
        var limits = SVG.Limits.untrusted
        limits.maxImagePixels = 16
        let svg = try SVGExecution.run(limits: limits) {
            SVG(dom: try DOM.SVG.parse(data: Data(xml.utf8)), options: .default)
        }
        let draws = svg.commands.filter {
            if case .draw = $0 { return true }
            return false
        }
        #expect(draws.count == 2)
    }
}
#endif
