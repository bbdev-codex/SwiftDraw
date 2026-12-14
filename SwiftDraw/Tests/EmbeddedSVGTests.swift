// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct EmbeddedSVGTests {
    private let blue = [UInt8](arrayLiteral: 0, 0, 255, 255)
    private let clear = [UInt8](repeating: 0, count: 4)
    private let child = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10" preserveAspectRatio="xMinYMin slice">
          <style>.ink { fill: blue }</style>
          <rect class="ink" width="10" height="10"/>
        </svg>
        """

    private func embed(_ xml: String, fit: String = "xMidYMid meet", mime: String = "image/svg+xml") -> String {
        """
        <svg width="100" height="60">
          <style>.ink { fill: red }</style>
          <image x="10" y="10" width="80" height="40" preserveAspectRatio="\(fit)"
                 href="data:\(mime);base64,\(Data(xml.utf8).base64EncodedString())"/>
        </svg>
        """
    }

    private func pixel(_ svg: SVG, _ x: Int, _ y: Int) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(
            CGContext(
                data: nil,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.translateBy(x: -CGFloat(x), y: 1 + CGFloat(y))
        ctx.scaleBy(x: 1, y: -1)
        CGRenderer(context: ctx).perform(svg.commands)
        let bytes = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 4))
    }

    @Test(arguments: ["image/svg+xml", "IMAGE/SVG+XML;charset=UTF-8", ""])
    func defaultsToMeetAndKeepsVectors(_ mime: String) throws {
        let svg = try SVG(parsing: Data(embed(child, mime: mime).utf8), limits: .untrusted)
        #expect(try pixel(svg, 20, 30) == clear)
        #expect(try pixel(svg, 50, 30) == blue)
        #expect(try pixel(svg, 80, 30) == clear)
        #expect(svg.commands.contains { if case .fill = $0 { true } else { false } })
    }

    @Test
    func outerAlignmentOverridesTheInnerAspectRuleAndClipsSlices() throws {
        let stretched = try SVG(parsing: Data(embed(child, fit: "none").utf8))
        #expect(try pixel(stretched, 20, 30) == blue)
        #expect(try pixel(stretched, 80, 30) == blue)
        let slice = try SVG(parsing: Data(embed(child, fit: "xMaxYMax slice").utf8))
        #expect(try pixel(slice, 84, 20) == blue)
        #expect(try pixel(slice, 84, 5) == clear)
        let visible = embed(child, fit: "xMaxYMax slice").replacingOccurrences(
            of: "<image ",
            with: "<image overflow='visible' "
        )
        #expect(try pixel(SVG(parsing: Data(visible.utf8)), 84, 5) == blue)
    }

    @Test
    func frameResolvesPercentagesAndPercentEncodedXML() throws {
        let xml = """
            <svg width="100" height="60">
              <image x="10" y="10" width="80" height="40"
              href="data:image/svg+xml;charset=utf-8,%3Csvg%3E%3Crect width='50%25' height='100%25' fill='%23000aff'/%3E%3C/svg%3E"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        #expect(try pixel(svg, 15, 24) == [0, 10, 255, 255])
        #expect(try pixel(svg, 55, 24) == clear)
    }

    #if canImport(zlib)
    @Test
    func svgzSharesTheOuterDocumentAllowance() throws {
        let encoded = """
            H4sIAAAAAAAC/7MpLktXKM9MKcmwVTc0MFBXyEjNTM8osVU3M1C3sylKTS7BJauQlpmTY6uelFOaqq5vZ6MPNMgOAL
            A2wgROAAAA
            """
        let compressed = try #require(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters))
        let svg = try SVG(parsing: compressed, limits: .untrusted)
        #expect(try pixel(svg, 20, 20) == blue)
        for mime in ["image/svg+xml", ""] {
            let xml = """
                <svg width="100" height="60">
                  <image width="100" height="60" href="data:\(mime);base64,\(encoded)"/>
                </svg>
                """
            let nested = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
            #expect(try pixel(nested, 15, 25) == blue)
            var limits = SVG.Limits.untrusted
            limits.maxInputBytes = xml.utf8.count + compressed.count
            let error = SVG.LimitError(resource: .inputBytes, limit: limits.maxInputBytes)
            #expect(throws: error) { _ = try SVG(parsing: Data(xml.utf8), limits: limits) }
        }
    }
    #endif

    @Test
    func referenceAndByteLimitsAreSharedAcrossDocuments() throws {
        let nested = embed(embed(child))
        var limits = SVG.Limits.untrusted
        limits.maxReferenceDepth = 1
        #expect(throws: SVG.LimitError(resource: .referenceDepth, limit: 1)) {
            _ = try SVG(parsing: Data(nested.utf8), limits: limits)
        }
        limits = .untrusted
        limits.maxEmbeddedBytes = embed(child).utf8.count
        let allowance = limits.maxEmbeddedBytes
        #expect(throws: SVG.LimitError(resource: .embeddedBytes, limit: allowance)) {
            _ = try SVG(parsing: Data(nested.utf8), limits: limits)
        }
        let svg = try SVG(parsing: Data(nested.utf8), limits: .untrusted)
        #expect(try pixel(svg, 50, 30) == blue)
    }

    private func filtered(_ xml: String, fit: String = "xMidYMid meet") -> String {
        """
        <svg width="100" height="60">
          <style>.ink { fill: red }</style>
          <filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="100" height="60">
            <feImage x="10" y="10" width="80" height="40" preserveAspectRatio="\(fit)"
                href="data:image/svg+xml;base64,\(Data(xml.utf8).base64EncodedString())"/>
          </filter>
          <rect width="100" height="60" fill="red" filter="url(#f)"/>
        </svg>
        """
    }

    @Test
    func embeddedFilterImagesUseTheirOwnStyleAndSubregion() throws {
        let svg = try SVG(parsing: Data(filtered(child).utf8), limits: .untrusted)
        #expect(try pixel(svg, 20, 30) == clear)
        #expect(try pixel(svg, 50, 30) == blue)
        #expect(try pixel(svg, 80, 30) == clear)
        let fill = try SVG(parsing: Data(filtered(child, fit: "none").utf8), limits: .untrusted)
        #expect(try pixel(fill, 20, 30) == blue)
        #expect(try pixel(fill, 80, 30) == blue)
        #expect(try pixel(fill, 95, 30) == clear)
    }

    enum Nesting: CaseIterable, Sendable { case filterInFilter, filterInImage, imageInFilter }

    @Test(arguments: Nesting.allCases)
    func referencesAcrossFiltersAndImagesShareDepth(_ nesting: Nesting) throws {
        let nested: String
        switch nesting {
        case .filterInFilter: nested = filtered(filtered(child))
        case .filterInImage: nested = embed(filtered(child))
        case .imageInFilter: nested = filtered(embed(child))
        }
        var limits = SVG.Limits.untrusted
        limits.maxReferenceDepth = 1
        #expect(throws: SVG.LimitError(resource: .referenceDepth, limit: 1)) {
            _ = try SVG(parsing: Data(nested.utf8), limits: limits)
        }
        let svg = try SVG(parsing: Data(nested.utf8), limits: .untrusted)
        #expect(try pixel(svg, 50, 30) == blue)
    }

    @Test
    func invalidFilterImageReportsMissingContentAndKeepsResourceErrors() throws {
        let counts = SVG.DiagnosticCounts()
        let svg = try SVG(parsing: Data(filtered("<svg").utf8), limits: .untrusted, diagnostics: counts.record)
        #expect(counts[.missingContent] == 1)
        #expect(try pixel(svg, 50, 30) == clear)
        var limits = SVG.Limits.untrusted
        limits.maxEmbeddedBytes = 20
        #expect(throws: SVG.LimitError(resource: .embeddedBytes, limit: 20)) {
            _ = try SVG(parsing: Data(filtered(child).utf8), limits: limits)
        }
    }

    @Test
    func externalFilterImageRequiresFallbackOnlyWhenFiltersAreEnabled() throws {
        let xml = """
            <svg width="100" height="60" xmlns:xlink="http://www.w3.org/1999/xlink">
              <filter id="f"><feImage xlink:href="photo.png"/></filter>
              <rect width="100" height="60" fill="blue" filter="url(#f)"/>
            </svg>
            """
        let counts = SVG.DiagnosticCounts()
        let svg = try SVG(parsingXML: xml, limits: .untrusted, diagnostics: counts.record)
        #expect(counts.counts == [.missingContent: 1])
        #expect(try pixel(svg, 50, 30) == clear)
        let plain = try SVG(parsingXML: xml, options: .disableFilters, limits: .untrusted) { issue in
            Issue.record("Unexpected diagnostic for a disabled filter: \(issue)")
        }
        #expect(try pixel(plain, 50, 30) == blue)
    }

    @Test
    func anIntentionallyHiddenImageNeedsNoResource() throws {
        let xml = "<svg width='100' height='60'><image href='file:///missing.svg' width='0' height='10'/></svg>"
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted) { issue in
            Issue.record("Unexpected diagnostic for hidden image: \(issue)")
        }
        #expect(try pixel(svg, 5, 5) == clear)
    }

    @Test
    func anExternalOrMalformedChildHasNoAmbientResolver() throws {
        for href in ["file:///missing.svg", "https://example.invalid/sample.svg", "data:image/svg+xml,%3Csvg"] {
            let xml = "<svg width='100' height='60'><image href='\(href)' width='10' height='10'/></svg>"
            let events = Mutex([SVG.Diagnostic]())
            let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted) { issue in
                events.withLock { $0.append(issue) }
                guard case .missingContent = issue else { Issue.record("Unexpected diagnostic"); return }
            }
            #expect(events.copy().count == 1)
            #expect(try pixel(svg, 5, 5) == clear)
        }
    }
}
#endif
