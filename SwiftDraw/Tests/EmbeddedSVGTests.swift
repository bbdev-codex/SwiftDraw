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
        // Patterns are positioned in the original bitmap space. Keep it independent of
        // the translation and flip that select a single document pixel.
        let baseCTM = ctx.ctm
        ctx.translateBy(x: -CGFloat(x), y: 1 + CGFloat(y))
        ctx.scaleBy(x: 1, y: -1)
        CGRenderer(context: ctx, baseCTM: baseCTM).perform(svg.commands)
        let bytes = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 4))
    }

    @Test
    func embeddedSVGUsesTheOuterMediaSelectionPerConcurrentLoad() throws {
        let document = embed(
            """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">
              <style>
                @media only screen { rect { fill: blue } }
                @media print { rect { fill: red } }
              </style>
              <rect width="10" height="10"/>
            </svg>
            """
        )
        let red: [UInt8] = [255, 0, 0, 255]
        DispatchQueue.concurrentPerform(iterations: 16) { index in
            do {
                let paper = index.isMultiple(of: 2)
                let result = try SVG(parsingXML: document, options: paper ? .printMedia : .default)
                #expect(try pixel(result, 50, 30) == (paper ? red : blue))
            } catch {
                Issue.record(error)
            }
        }
        #expect(try pixel(SVG(parsingXML: document), 50, 30) == blue)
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

    enum DeepImage: CaseIterable, Sendable {
        case images, masks, patterns, filterImages, defaultGroups, defaultLinks

        var limits: SVG.Limits {
            self == .defaultGroups || self == .defaultLinks ? .default : .untrusted
        }

        func source() -> String {
            let viewport = "<svg width='8' height='8'>"
            let square = "<rect width='8' height='8' fill='white'/>"
            // Root + 15 inline viewports + ordinary containers + the leaf shape.
            let count = self == .defaultGroups || self == .defaultLinks ? 495 : 79
            let tag = self == .defaultLinks ? "a" : "g"
            var leaf =
                String(repeating: viewport, count: 15)
                + String(repeating: "<\(tag)>", count: count) + square
                + String(repeating: "</\(tag)>", count: count)
                + String(repeating: "</svg>", count: 15)
            var defs = ""
            for index in 0..<16 {
                let id = "s\(index)"
                if index == 0 || (self != .masks && self != .patterns) {
                    let data = Data((viewport + leaf + "</svg>").utf8)
                    let uri = "data:image/svg+xml;base64," + data.base64EncodedString()
                    if self == .filterImages {
                        leaf = """
                            <defs><filter id='f' filterUnits='userSpaceOnUse' x='0' y='0' width='8' height='8'>
                              <feImage href='\(uri)' x='0' y='0' width='8' height='8'/>
                            </filter></defs>
                            <rect width='8' height='8' fill='red' filter='url(#f)'/>
                            """
                    } else {
                        leaf = "<image width='8' height='8' href='\(uri)'/>"
                    }
                } else if self == .masks {
                    defs +=
                        "<mask id='\(id)' maskUnits='userSpaceOnUse' x='0' y='0' width='8' height='8'>\(leaf)</mask>"
                    leaf = "<rect width='8' height='8' fill='white' mask='url(#\(id))'/>"
                } else {
                    defs += "<pattern id='\(id)' patternUnits='userSpaceOnUse' width='8' height='8'>\(leaf)</pattern>"
                    leaf = "<rect width='8' height='8' fill='url(#\(id))'/>"
                }
            }
            return viewport + "<defs>\(defs)</defs>" + leaf + "</svg>"
        }
    }

    @Test(arguments: DeepImage.allCases)
    func nestedViewportsFitAWorkerStackThroughPDFReplay(_ input: DeepImage) throws {
        let data = Data(input.source().utf8)
        let outcome = Mutex<Result<[[UInt8]], any Swift.Error>?>(nil)
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            let result = Result { try Self.renderDeepImage(data, limits: input.limits) }
            outcome.withLock { $0 = result }
            done.signal()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        try #require(done.wait(timeout: .now() + 30) == .success)
        let result = try #require(outcome.withLock { $0 })
        let white: [UInt8] = [255, 255, 255, 255]
        #expect(try result.get() == [white, white])
    }

    private static func renderDeepImage(_ data: Data, limits: SVG.Limits) throws -> [[UInt8]] {
        let counts = SVG.DiagnosticCounts()
        let svg = try SVG(parsing: data, limits: limits, diagnostics: counts.record)
        let bounds = CGRect(x: 0, y: 0, width: 8, height: 8)
        guard svg.hasDrawingCommands, counts[.missingContent] == 0,
            let context = CGContext(
                data: nil,
                width: 8,
                height: 8,
                bitsPerComponent: 8,
                bytesPerRow: 32,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ), let buffer = context.data
        else { return [] }
        let pixel = buffer.assumingMemoryBound(to: UInt8.self) + 4 * 32 + 4 * 4
        context.clear(bounds)
        try context.draw(svg, limits: limits)
        let direct = Array(UnsafeBufferPointer(start: pixel, count: 4))
        let pdf = try svg.pdfData(size: bounds.size, limits: limits, maxBytes: 1024 * 1024)
        guard let provider = CGDataProvider(data: pdf as CFData), let page = CGPDFDocument(provider)?.page(at: 1)
        else { return [direct] }
        context.clear(bounds)
        context.drawPDFPage(page)
        return [direct, Array(UnsafeBufferPointer(start: pixel, count: 4))]
    }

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

    @Test(arguments: ["", "width='100%' height='100%'", "width='300' height='150'"], [0, 100, 600])
    func localFilterCoordinatesBelongToTheChildViewport(region: String, outer: Int) throws {
        let child = """
            <svg xmlns="http://www.w3.org/2000/svg" width="150" height="75" viewBox="0 0 300 150">
              <defs>
                <rect id="bar" width="75" height="150" fill="blue"/>
                <filter id="f" x="0" y="0" filterUnits="userSpaceOnUse" \(region)>
                  <feImage href="#bar" x="225" y="0" width="75" height="150"/>
                </filter>
              </defs>
              <rect width="300" height="150" fill="red" filter="url(#f)"/>
            </svg>
            """
        let xml: String
        if outer == 0 {
            xml = child
        } else {
            xml = """
                <svg width="\(outer)" height="\(outer / 2)">
                  <image width="\(outer)" height="\(outer / 2)"
                         href="data:image/svg+xml;base64,\(Data(child.utf8).base64EncodedString())"/>
                </svg>
                """
        }
        let svg = try SVG(parsingXML: xml, limits: .untrusted) { issue in
            Issue.record("Unexpected diagnostic for a child viewport: \(issue)")
        }
        let width = outer == 0 ? 150 : outer
        #expect(try pixel(svg, width * 7 / 8, width / 4) == blue)
        #expect(try pixel(svg, width / 2, width / 4) == clear)
    }

    // Preserve SwiftDraw's viewport paint when the CSS background is the root's only content.
    @Test(arguments: [false, true])
    func documentBackgroundProvidesBoundsForLocalFilterImages(embedded: Bool) throws {
        let document = """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="60" style="background:red" filter="url(#f)">
              <defs>
                <rect id="bar" width="50" height="60" fill="blue"/>
                <filter id="f"><feImage href="#bar" x="0" y="0" width="100" height="60"/></filter>
              </defs>
            </svg>
            """
        let xml = embedded ? embed(document) : document
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        #expect(try pixel(svg, 35, 30) == blue)
        #expect(try pixel(svg, 65, 30) == clear)
    }

    @Test
    func nestedViewportsDoNotPaintDocumentBackgrounds() throws {
        let xml = """
            <svg width="100" height="60" style="background:blue">
              <svg x="10" y="10" width="80" height="40" style="background:red"/>
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        #expect(try pixel(svg, 50, 30) == blue)
    }

    @Test(arguments: ["f", "missing"], [false, true])
    func disablingFiltersSkipsLocalImageExpansion(id: String, embedded: Bool) throws {
        let xml = """
            <svg width="100" height="60">
              <defs><g id="art"><image href="offline.png" width="10" height="10"/></g></defs>
              <filter id="f"><feImage href="#art"/></filter>
              <rect width="100" height="60" fill="blue" filter="url(#\(id))"/>
            </svg>
            """
        var limits = SVG.Limits.untrusted
        limits.maxReferences = embedded ? 1 : 0
        let svg = try SVG(
            parsingXML: embedded ? embed(xml) : xml,
            options: [.disableFilters, .hideUnsupportedFilters],
            limits: limits
        ) { issue in
            Issue.record("Unexpected diagnostic for a disabled filter: \(issue)")
        }
        #expect(try pixel(svg, 50, 30) == blue)
    }

    @Test(arguments: ["url(#f)", "url(#f) opacity(1)", "opacity(1) url(#f)"])
    func unusedLocalFilterImageLeavesTheSelectedFloodIntact(filter: String) throws {
        let xml = """
            <svg width="100" height="60">
              <defs><g id="art"><image href="offline.png" width="10" height="10"/></g></defs>
              <filter id="f"><feImage href="#art"/><feFlood flood-color="blue"/></filter>
              <g filter="\(filter)">
                <rect x="20" y="10" width="60" height="40" fill="red"/>
              </g>
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted) { issue in
            Issue.record("Unexpected diagnostic for an unused filter image: \(issue)")
        }
        #expect(try pixel(svg, 50, 30) == blue)
        #expect(try pixel(svg, 5, 30) == clear)
    }

    @Test
    func anIntentionallyHiddenImageNeedsNoResource() throws {
        let xml = "<svg width='100' height='60'><image href='file:///missing.svg' width='0' height='10'/></svg>"
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted) { issue in
            Issue.record("Unexpected diagnostic for hidden image: \(issue)")
        }
        #expect(try pixel(svg, 5, 5) == clear)
    }

    @Test(arguments: ["switch", "pattern", "mask", "marker"])
    func aDirectNestedViewportKeepsItsPositionScaleAndClip(_ container: String) throws {
        let viewport = """
            <svg x="20" width="20" height="60" viewBox="0 0 10 30">
              <rect width="40" height="30" fill="blue"/>
            </svg>
            """
        let body: String
        switch container {
        case "pattern":
            body = """
                <pattern id="p" width="1" height="1">\(viewport)</pattern>
                <rect width="100" height="60" fill="url(#p)"/>
                """
        case "mask":
            body = """
                <mask id="m" mask-type="alpha">\(viewport)</mask>
                <rect width="100" height="60" fill="blue" mask="url(#m)"/>
                """
        case "marker":
            body = """
                <marker id="arrow" markerUnits="userSpaceOnUse" markerWidth="100" markerHeight="60">
                  \(viewport)
                </marker>
                <line x2="10" marker-start="url(#arrow)"/>
                """
        default:
            body = "<switch>\(viewport)</switch>"
        }
        let xml = "<svg width='100' height='60'>\(body)</svg>"
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        #expect(try pixel(svg, 5, 15) == clear)
        #expect(try pixel(svg, 35, 45) == blue)
        #expect(try pixel(svg, 45, 15) == clear)
    }

    @Test(arguments: ["image", "use"])
    func zeroOpacityDoesNotRemoveGeometryFromAGroupFilter(element: String) throws {
        let href = element == "use" ? "#extent" : "data:image/svg+xml;base64," + Data(child.utf8).base64EncodedString()
        let xml = """
            <svg width="100" height="60">
              <defs>
                <rect id="extent" width="20" height="20"/>
                <filter id="f" x="0" y="0" width="1" height="1"><feFlood flood-color="blue"/></filter>
              </defs>
              <g filter="url(#f)">
                <rect width="10" height="30" fill="red"/>
                <\(element) opacity="0" x="60" y="10" width="20" height="20" href="\(href)"/>
              </g>
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        #expect(try pixel(svg, 70, 20) == blue)
        #expect(try pixel(svg, 90, 20) == clear)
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
