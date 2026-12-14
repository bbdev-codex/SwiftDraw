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

    @Test(
        arguments: [
            ("data:", "x"),
            ("data:image/png;base64,", "A"),
            ("data:image/png;base64,", "%41"),
        ] as [(String, String)]
    )
    func malformedURLsPayForTheScanBeforeDecoding(header: String, unit: String) throws {
        let url = try #require(URL(maybeData: header + String(repeating: unit, count: 4_097)))
        var limits = SVG.Limits.untrusted
        limits.maxEmbeddedBytes = 0
        try SVGExecution.run(limits: limits) { #expect(url.decodedData == nil) }
        limits.maxWork = 128
        #expect(throws: SVG.LimitError(resource: .work, limit: 128)) {
            _ = try SVGExecution.run(limits: limits) { url.decodedData }
        }
    }

    @Test
    func anImageDefinitionSharesItsPayloadAcrossUses() throws {
        let image = #"<image id="picture" width="4" height="4" href="data:image/png;base64,AQID"/>"#
        let xml = """
            <svg width="16" height="8">
                <defs>\(image)</defs><use href="#picture"/><use href="#picture" x="8"/>
            </svg>
            """
        let document = try DOM.SVG.parse(data: Data(xml.utf8))
        let builder = LayerTree.Builder(svg: document)
        var limits = SVG.Limits.untrusted
        limits.maxEmbeddedBytes = 2
        #expect(throws: SVG.LimitError(resource: .embeddedBytes, limit: 2)) {
            _ = try SVGExecution.run(limits: limits) { builder.makeLayer() }
        }
        limits.maxEmbeddedBytes = 3
        let draws = try SVGExecution.run(limits: limits) {
            let layer = builder.makeLayer()
            let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
            return generator.renderCommands(for: layer, colorConverter: .default).filter {
                if case .draw = $0 { return true }
                return false
            }
        }
        #expect(draws.count == 2)
    }

    @Test
    func invalidPayloadIsScannedOnlyOncePerImageDefinition() throws {
        let url = try #require(URL(maybeData: "data:image/png;base64," + String(repeating: "A", count: 4_097)))
        let image = DOM.Image(href: url)
        let builder = LayerTree.Builder(svg: DOM.SVG(width: 10, height: 10))
        var limits = SVG.Limits.untrusted
        limits.maxWork = 300
        try SVGExecution.run(limits: limits) {
            #expect(builder.makeContents(from: image, with: .init()) == nil)
            #expect(builder.makeContents(from: image, with: .init()) == nil)
        }
    }
}

#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO

struct SVGRasterLimitsTests {
    private func raster(width: Int, height: Int, type: String = "public.png") throws -> Data {
        let ctx = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        )
        let image = try #require(ctx.makeImage())
        let data = NSMutableData()
        let writer = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, type as CFString, 1, nil)
        )
        CGImageDestinationAddImage(writer, image, nil)
        try #require(CGImageDestinationFinalize(writer))
        return data as Data
    }

    @Test
    func checksFirstFramePixelsBeforeDecoding() throws {
        let png = try raster(width: 20, height: 20)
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
        let png = try raster(width: 1, height: 10)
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
        let data = try raster(width: 1, height: 1)
        #expect(LayerTree.Image.Bitmap.jpeg(data).makeCGImage() == nil)
        #expect(LayerTree.Image.Bitmap.png(Data("<svg/>".utf8)).makeCGImage() == nil)
        #expect(LayerTree.Image.Bitmap.png(Data("%PDF-1.7".utf8)).makeCGImage() == nil)
    }

    @Test
    func reportsUnreadablePixelDataDespiteValidDimensions() throws {
        var png = try raster(width: 20, height: 20)
        let chunk = try #require(png.range(of: Data("IDAT".utf8)))
        // Preserve the container and dimensions but remove the compression method.
        png[chunk.upperBound] = 0
        let url = "data:image/png;base64,\(png.base64EncodedString())"
        let xml = """
            <svg width="40" height="20">
              <image width="20" height="20" href="\(url)"/>
              <image x="20" width="20" height="20" href="\(url)"/>
            </svg>
            """
        let issues = SVG.DiagnosticCounts()
        let svg = try SVG(parsingXML: xml, limits: .untrusted, diagnostics: issues.record)
        #expect(issues[.missingContent] == 1)
        let draws = svg.commands.filter {
            if case .draw = $0 { return true }
            return false
        }
        #expect(draws.isEmpty)
    }

    @Test
    func acceptsAnEmbeddedJPEGWithNoDeclaredMediaType() throws {
        let bytes = try raster(width: 3, height: 5, type: "public.jpeg")
        let url = try #require(URL(maybeData: "data:;base64,\n\(bytes.base64EncodedString())"))
        let result = try #require(url.decodedData)
        #expect(result.mimeType == "image/jpeg")
        let frame = try #require(LayerTree.Image(mimeType: result.mimeType, data: result.data)?.bitmap.makeCGImage())
        #expect(frame.width == 3)
        #expect(frame.height == 5)
        let unknown = try #require(URL(maybeData: "data:;base64,f00d"))
        #expect(unknown.decodedData == nil)
    }

    @Test(arguments: ["image/gif", ""])
    func drawsTheFirstGIFFrameInImagesAndFilters(mime: String) throws {
        let url = "data:\(mime);base64,R0lGODlhAQABAIAAAOBIOP///ywAAAAAAQABAAACAkQBADs="
        let xml = """
            <svg width="20" height="10">
              <filter id="red" x="0" y="0" width="1" height="1">
                <feImage href="\(url)"/>
              </filter>
              <image width="10" height="10" href="\(url)"/>
              <rect x="10" width="10" height="10" filter="url(#red)"/>
            </svg>
            """
        let svg = try #require(SVG(xml: xml))
        let ctx = try #require(
            CGContext(
                data: nil,
                width: 20,
                height: 10,
                bitsPerComponent: 8,
                bytesPerRow: 80,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        try ctx.draw(svg, limits: .untrusted)
        let pixels = try #require(ctx.data?.assumingMemoryBound(to: UInt8.self))
        for offset in [5, 15] {
            let i = (5 * 20 + offset) * 4
            #expect(pixels[i] > 180)
            #expect(pixels[i + 1] < 100)
            #expect(pixels[i + 2] < 100)
            #expect(pixels[i + 3] == 255)
        }
    }

    @Test
    func repeatedInvalidRasterSharesTheFailedProbeAcrossPlacements() throws {
        let generator = LayerTree.CommandGenerator(provider: CGProvider(), size: .zero, options: .default)
        let first = LayerTree.Image(bitmap: .png(Data([1, 2, 3])))
        var second = first
        second.origin = .init(8, 4)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 1
        try SVGExecution.run(limits: limits) {
            #expect(generator.renderCommands(for: first).isEmpty)
            #expect(generator.renderCommands(for: second).isEmpty)
        }
    }

    @Test
    func imageLimitFailureDoesNotCacheABrokenBitmap() throws {
        let generator = LayerTree.CommandGenerator(provider: CGProvider(), size: .zero, options: .default)
        let image = LayerTree.Image(bitmap: .png(try raster(width: 4, height: 4)))
        var limits = SVG.Limits.untrusted
        limits.maxImagePixels = 15
        #expect(throws: SVG.LimitError(resource: .imagePixels, limit: 15)) {
            _ = try SVGExecution.run(limits: limits) { generator.renderCommands(for: image) }
        }
        let draws = try SVGExecution.run(limits: .untrusted) { generator.renderCommands(for: image) }
        #expect(draws.count == 1)
    }

    @Test
    func sameImageAtTwoLocationsIsDecodedOnce() throws {
        let base64 = try raster(width: 4, height: 4).base64EncodedString()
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
