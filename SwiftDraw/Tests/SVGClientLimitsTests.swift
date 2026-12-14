// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

// Keep the imports client-only. This file is also a compile check with MemberImportVisibility.
import SwiftDraw
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
#endif

struct SVGClientLimitsTests {
    @Test
    func limitsExposeMutableIndependentCopies() {
        var value = SVG.Limits.untrusted
        value.maxInputBytes = 1
        #expect(SVG.Limits.untrusted.maxInputBytes > value.maxInputBytes)
        #expect(SVG.Limits.default == SVG.Limits())
        #expect(Set([value, .untrusted, .default]).count == 3)
        let failure = SVG.LimitError(resource: .inputBytes, limit: 1)
        #expect(failure.limit == value.maxInputBytes)
        #expect(failure.resource.rawValue == "inputBytes")
        #expect(failure.resource == SVG.LimitError.Resource.inputBytes)
    }

    #if canImport(CoreGraphics)
    @Test
    func publicErrorsCrossParsingDrawingAndPDFBoundaries() throws {
        let data = Data(#"<svg width="4" height="4"><rect width="4" height="4"/></svg>"#.utf8)
        var limits = SVG.Limits.untrusted
        limits.maxInputBytes = data.count - 1
        #expect(throws: SVG.LimitError(resource: .inputBytes, limit: data.count - 1)) {
            _ = try SVG(parsing: data, limits: limits)
        }
        limits.maxInputBytes = data.count
        let svg = try SVG(parsing: data, limits: limits)
        let context = try #require(
            CGContext(
                data: nil,
                width: 4,
                height: 4,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        limits.maxOutputPixels = 15
        #expect(throws: SVG.LimitError(resource: .outputPixels, limit: 15)) {
            try context.draw(svg, limits: limits)
        }
        #expect(throws: SVG.LimitError(resource: .outputPixels, limit: 15)) {
            _ = try svg.pdfData(limits: limits)
        }
        limits.maxOutputPixels = 16
        try context.draw(svg, limits: limits)
        #expect(try !svg.pdfData(limits: limits).isEmpty)
    }
    #endif
}
