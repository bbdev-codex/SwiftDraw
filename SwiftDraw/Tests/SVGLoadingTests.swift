// SPDX-License-Identifier: Zlib
// SwiftDraw fork addition.
import Foundation
import Testing

#if canImport(CoreGraphics)
import CoreGraphics
import Darwin
import SwiftDrawDOM
@testable import SwiftDraw

struct SVGLoadingTests {
    private let filtered = """
        <svg xmlns="http://www.w3.org/2000/svg" width="36" height="20">
            <filter id="blur"><feGaussianBlur stdDeviation="2"/></filter>
            <rect x="4" y="4" width="24" height="12" filter="url(#blur)"/>
        </svg>
        """

    private func withFile(_ xml: String, test: (URL) throws -> Void) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).svg")
        try Data(xml.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try test(file)
    }

    @Test
    func fileCacheEvictsTheLeastRecentlyUsedValueBeforeInserting() throws {
        let icon = try SVG(parsingXML: "<svg width='16' height='16'><circle r='2'/></svg>")
        let urls = (0..<6).map { URL(fileURLWithPath: "/icon-\($0).svg") }
        let cost = icon.retainedByteCost + urls[0].absoluteString.utf8.count
        let cache = SVGGCache(totalCostLimit: 3 * cost)
        for url in urls.prefix(3) { cache.setSVG(icon, for: url) }
        #expect(cache.currentCost == 3 * cost)
        #expect(cache.svg(fileURL: urls[0]) == icon)
        cache.setSVG(icon, for: urls[3])
        #expect(cache.svg(fileURL: urls[1]) == nil)
        cache.setSVG(icon, for: urls[3])
        #expect(cache.currentCost == 3 * cost)
        cache.setSVG(icon, for: urls[4])
        #expect(cache.svg(fileURL: urls[2]) == nil)
        #expect(cache.svg(fileURL: urls[0]) == icon)
        #expect(cache.svg(fileURL: urls[4]) == icon)
        let tooLarge = try SVG(
            parsingXML: "<svg width='1' height='2'><title>\(String(repeating: "t", count: 4096))</title></svg>"
        )
        #expect(tooLarge.retainedByteCost > 3 * cost)
        cache.setSVG(tooLarge, for: urls[0])
        #expect(cache.currentCost == 2 * cost)
        #expect(cache.svg(fileURL: urls[0]) == nil)
        #expect(cache.svg(fileURL: urls[3]) == icon)
        #expect(cache.svg(fileURL: urls[4]) == icon)
        cache.removeAll()
        #expect(cache.currentCost == 0)
        #expect(cache.svg(fileURL: urls[3]) == nil)
        cache.setSVG(icon, for: urls[5])
        #expect(cache.currentCost == cost)
        let unrestricted = SVGGCache(totalCostLimit: 0)
        for url in urls { unrestricted.setSVG(icon, for: url) }
        #expect(unrestricted.currentCost == cost * urls.count)
        let disabled = SVGGCache(totalCostLimit: -1)
        disabled.setSVG(icon, for: urls[0])
        #expect(disabled.currentCost == 0)
    }

    @Test
    func concurrentFileCacheChangesRespectTheAggregateBudget() throws {
        let icons = try (0..<9).map { try SVG(parsingXML: "<svg width='16' height='16'><title>\($0)</title></svg>") }
        let urls = icons.indices.map { URL(fileURLWithPath: "/icon-\($0).svg") }
        let cost = icons[0].retainedByteCost + urls[0].absoluteString.utf8.count
        let limit = cost * 5
        let cache = SVGGCache(totalCostLimit: limit)
        DispatchQueue.concurrentPerform(iterations: 384) { index in
            let i = index % icons.count
            cache.setSVG(icons[i], for: urls[i])
            if let hit = cache.svg(fileURL: urls[i]) {
                #expect(hit.title == String(i))
            }
            let bytes = cache.currentCost
            #expect((0...limit).contains(bytes))
            #expect(bytes.isMultiple(of: cost))
            if index.isMultiple(of: 53) { cache.removeAll() }
        }
        let hits = urls.filter { cache.svg(fileURL: $0) != nil }
        #expect(cache.currentCost == hits.count * cost)
    }

    @Test
    func printMediaSeparatesFileCacheEntriesAndCombinesWithFilterOptions() throws {
        let document = filtered.replacingOccurrences(
            of: "<filter",
            with: """
                <style media="screen">rect { fill: red }</style>
                <style>@media print { rect { fill: blue } }</style>
                <filter
                """
        )
        let printMode = SVG.Options.printMedia
        try withFile(document) { url in
            let screen = try #require(SVG(fileURL: url))
            let printVersion = try #require(SVG(fileURL: url, options: printMode))
            #expect(printVersion != screen)
            #expect(SVGGCache.shared.svg(fileURL: url) == nil)
            let unfiltered = try SVG(parsingFileAt: url, options: [printMode, .disableFilters])
            #expect(unfiltered != printVersion)
            #expect(unfiltered != SVG(xml: document, options: .disableFilters))
            #expect(printVersion == SVG(data: Data(document.utf8), options: printMode))
            #expect(screen == SVG(fileURL: url))
            #expect(SVGGCache.shared.svg(fileURL: url) == screen)
        }
    }

    @Test
    func xmlForwardsFilterPolicy() throws {
        let data = Data(filtered.utf8)
        let disabled = try #require(SVG(data: data, options: .disableFilters))
        #expect(disabled != SVG(data: data))
        #expect(disabled == SVG(xml: filtered, options: .disableFilters))
    }

    @Test
    func checkedSourcesEnforceByteLimitsEvenWhenAlreadyCached() throws {
        let xml = filtered.replacingOccurrences(of: "<rect ", with: "<title>潮</title><rect ")
        let count = xml.utf8.count
        try withFile(xml) { url in
            let warm = try #require(SVG(fileURL: url))
            var limits = SVG.Limits.untrusted
            limits.maxInputBytes = count
            let file = try SVG(parsingFileAt: url, options: .disableFilters, limits: limits)
            let string = try SVG(parsingXML: xml, options: .disableFilters, limits: limits)
            #expect(file == string)
            #expect(file.title == "潮")
            #expect(file != warm)
            #expect(SVGGCache.shared.svg(fileURL: url) == warm)
            limits.maxInputBytes -= 1
            let error = SVG.LimitError(resource: .inputBytes, limit: count - 1)
            #expect(throws: error) { try SVG(parsingFileAt: url, limits: limits) }
            #expect(throws: error) { try SVG(parsingXML: xml, limits: limits) }
            limits.maxInputBytes = count
            limits.maxElements = 1
            #expect(throws: SVG.LimitError(resource: .elements, limit: 1)) {
                try SVG(parsingFileAt: url, limits: limits)
            }
        }
    }

    @Test
    func checkedSourcesForwardViewportAndPerCallDiagnostics() throws {
        let xml = #"<svg width="50%" height="100%"><unknown/></svg>"#
        let size = CGSize(width: 180, height: 70)
        let fromFile = Mutex([SVG.Diagnostic]())
        let fromString = Mutex([SVG.Diagnostic]())
        try withFile(xml) { url in
            let file = try SVG(parsingFileAt: url, defaultViewport: size) { diagnostic in
                fromFile.withLock { $0.append(diagnostic) }
            }
            let string = try SVG(parsingXML: xml, defaultViewport: size) { diagnostic in
                fromString.withLock { $0.append(diagnostic) }
            }
            #expect(file.size == CGSize(width: 90, height: 70))
            #expect(file == string)
            #expect(!fromString.copy().isEmpty)
            #expect(fromString.copy() == fromFile.copy())
        }
        let remote = try #require(URL(string: "https://example.invalid/logo.svg"))
        #expect(throws: CocoaError.self) { try SVG(parsingFileAt: remote) }
    }

    @Test
    func xmlUsesUTF8BytesAndRespectsCancellation() async throws {
        let xml = #"<svg width="12" height="12"><title>木</title><circle r="3"/></svg>"#
        let cancelled = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return SVG(xml: xml) == nil
        }.value
        #expect(cancelled)

        var limits = SVG.Limits.untrusted
        limits.maxInputBytes = xml.utf8.count
        let accepted = try SVGExecution.run(limits: limits) { SVG(xml: xml) }
        #expect(accepted?.title == "木")
        limits.maxInputBytes -= 1
        #expect(throws: SVG.LimitError(resource: .inputBytes, limit: xml.utf8.count - 1)) {
            try SVGExecution.run(limits: limits) { SVG(xml: xml) }
        }
    }

    @Test
    func cachedFileRespectsOptions() throws {
        try withFile(filtered) { url in
            let first = try #require(SVG(fileURL: url))
            let disabled = try #require(SVG(fileURL: url, options: .disableFilters))
            #expect(first != disabled)
            #expect(disabled == SVG(data: Data(filtered.utf8), options: .disableFilters))
            #expect(first == SVG(fileURL: url))
        }
    }

    @Test
    func equalSizeAndTimestampDoNotKeepOldContents() throws {
        try withFile(filtered) { url in
            let stamp = Date(timeIntervalSince1970: 1_700_000_000)
            let manager = FileManager.default
            try manager.setAttributes([.modificationDate: stamp], ofItemAtPath: url.path)
            let first = try #require(SVG(fileURL: url))
            let second = Data(filtered.replacingOccurrences(of: "36", with: "42").utf8)
            try second.write(to: url, options: .atomic)
            try manager.setAttributes([.modificationDate: stamp], ofItemAtPath: url.path)
            #expect(SVG(fileURL: url)?.size.width == 42)
            #expect(SVG(fileURL: url) != first)
            try manager.removeItem(at: url)
            #expect(SVG(fileURL: url) == nil)
        }
    }
    @Test
    func percentagesUseTheRequestedViewport() throws {
        let xml = #"<svg width="50%" height="25%"><rect width="20" height="10"/></svg>"#
        let viewport = CGSize(width: 120, height: 80)
        let expected = CGSize(width: 60, height: 20)
        let data = Data(xml.utf8)
        #expect(throws: SVG.ParseError.unresolvedSize) { try SVG(parsing: data) }
        #expect(SVG(xml: xml, defaultViewport: viewport)?.size == expected)
        #expect(SVG(data: data, defaultViewport: viewport)?.size == expected)
        try withFile(xml) { url in
            #expect(SVG(fileURL: url, defaultViewport: viewport)?.size == expected)
            #expect(SVG(fileURL: url, defaultViewport: expected)?.size == CGSize(width: 30, height: 5))
            #expect(SVGGCache.shared.svg(fileURL: url) == nil)
        }
    }

    @Test
    func manualCacheAndAutomaticSnapshotsAreSeparate() throws {
        try withFile(filtered) { url in
            let original = try #require(SVG(fileURL: url))
            #expect(SVGGCache.shared.svg(fileURL: url) == original)
            try Data(filtered.replacingOccurrences(of: "36", with: "42").utf8).write(to: url)
            #expect(SVGGCache.shared.svg(fileURL: url) == nil)
            SVGGCache.shared.setSVG(original, for: url)
            #expect(SVGGCache.shared.svg(fileURL: url) == original)
            #expect(SVG(fileURL: url)?.size.width == 42)
        }
    }

    @Test(arguments: [CGFloat(-1), .zero, .infinity, .nan, .greatestFiniteMagnitude])
    func invalidViewports(_ width: CGFloat) {
        let viewport = CGSize(width: width, height: 20)
        #expect(throws: SVG.ParseError.invalidViewport) {
            try SVG(parsing: Data(filtered.utf8), defaultViewport: viewport)
        }
    }

    @Test
    func fileLoadsRejectNonFilesAndOversizedSources() throws {
        let remote = try #require(URL(string: "https://example.invalid/logo.svg"))
        #expect(throws: CocoaError.self) { try SVGGCache.Source(fileURL: remote, options: [], viewport: nil) }
        try withFile(filtered) { url in
            let file = try FileHandle(forWritingTo: url)
            try file.truncate(atOffset: UInt64(SVG.Limits.default.maxInputBytes + 1))
            try file.close()
            #expect(throws: SVG.LimitError(resource: .inputBytes, limit: SVG.Limits.default.maxInputBytes)) {
                try SVGGCache.Source(fileURL: url, options: [], viewport: nil)
            }
            try FileManager.default.removeItem(at: url)
            try #require(mkfifo(url.path, 0o600) == 0)
            #expect(throws: CocoaError.self) { try SVGGCache.Source(fileURL: url, options: [], viewport: nil) }
        }
    }

    @Test
    func inputLimitIsInclusive() throws {
        var limits = SVG.Limits.untrusted
        let data = Data(filtered.utf8)
        limits.maxInputBytes = data.count
        _ = try SVG(parsing: data, limits: limits)
        limits.maxInputBytes -= 1
        #expect(throws: SVG.LimitError(resource: .inputBytes, limit: data.count - 1)) {
            try SVG(parsing: data, limits: limits)
        }
    }
}
#endif
