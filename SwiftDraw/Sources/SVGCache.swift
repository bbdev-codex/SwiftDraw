//
//  SVG.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 24/5/17.
//  Copyright 2020 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

import SwiftDrawDOM
public import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
import Darwin

public final class SVGGCache: Sendable {

    public static let shared = SVGGCache()

    nonisolated(unsafe) private let cache: NSCache<NSURL, Entry>

    public init(totalCostLimit: Int = defaultTotalCostLimit) {
        self.cache = NSCache()
        cache.totalCostLimit = totalCostLimit
    }

    /// Explicitly inserted values are caller-managed. Automatically cached files must still match on disk.
    public func svg(fileURL: URL) -> SVG? {
        guard let entry = cache.object(forKey: fileURL as NSURL) else { return nil }
        if let source = entry.source {
            guard source.options == .default, source.viewport == nil,
                source == (try? Source(fileURL: fileURL, options: .default, viewport: nil))
            else { return nil }
        }
        return entry.value
    }

    public func setSVG(_ svg: SVG, for fileURL: URL) {
        setSVG(svg, for: fileURL, source: nil)
    }

    func svg(fileURL: URL, matching source: Source) -> SVG? {
        guard let entry = cache.object(forKey: fileURL as NSURL), source == entry.source else { return nil }
        return entry.value
    }

    func setSVG(_ svg: SVG, for fileURL: URL, source: Source?) {
        let snapshot = (source?.data.count ?? 0).addingReportingOverflow(fileURL.absoluteString.utf8.count)
        let cost = svg.retainedByteCost.addingReportingOverflow(snapshot.partialValue)
        let limit = cache.totalCostLimit
        // NSCache's limit is advisory. A single oversize document must not displace
        // every other entry or leave a stale caller-managed value at the same URL.
        guard !snapshot.overflow, !cost.overflow, limit == 0 || cost.partialValue <= limit else {
            cache.removeObject(forKey: fileURL as NSURL)
            return
        }
        cache.setObject(Entry(svg, source: source), forKey: fileURL as NSURL, cost: cost.partialValue)
    }

    private final class Entry: NSObject {
        let value: SVG
        let source: Source?

        init(_ value: SVG, source: Source?) {
            self.value = value
            self.source = source
        }
    }

    /// Retain one immutable snapshot per URL. A concurrent replacement can cause a cache miss, never a stale hit.
    struct Source: Equatable {
        let options: SVG.Options
        let viewport: CGSize?
        let data: Data

        init(fileURL url: URL, options: SVG.Options, viewport: CGSize?) throws {
            self.options = options
            self.viewport = viewport
            try Task.checkCancellation()
            let limit = SVG.Limits.default.maxInputBytes
            guard url.isFileURL, ["", "localhost"].contains(url.host?.lowercased() ?? ""),
                url.user == nil, url.password == nil, url.port == nil
            else { throw CocoaError(.fileReadUnsupportedScheme) }

            // Check the open descriptor itself. A replacement with a pipe must not block waiting for a writer.
            let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
                guard let path else { return -1 }
                return open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
            }
            guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
            defer { _ = Darwin.close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            guard info.st_size <= limit else { throw SVG.LimitError(resource: .inputBytes, limit: limit) }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: min(max(1, Int(info.st_size)), 64 * 1024))
            while true {
                try Task.checkCancellation()
                let count = Darwin.read(fd, &buffer, buffer.count)
                if count == 0 { break }
                if count == -1 && errno == EINTR { continue }
                guard count > 0 else { throw CocoaError(.fileReadUnknown) }
                guard count <= limit - data.count else {
                    throw SVG.LimitError(resource: .inputBytes, limit: limit)
                }
                data.append(buffer, count: count)
            }
            self.data = data
        }
    }

    public static var defaultTotalCostLimit: Int {
        #if canImport(WatchKit)
        // 2 MB
        return 2 * 1024 * 1024
        #elseif canImport(AppKit)
        // 200 MB
        return 200 * 1024 * 1024
        #else
        // 50 MB
        return 50 * 1024 * 1024
        #endif
    }
}
#endif
