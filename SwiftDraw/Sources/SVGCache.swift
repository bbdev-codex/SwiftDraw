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
import Dispatch

public final class SVGGCache: Sendable {

    public static let shared = SVGGCache()

    // SwiftDraw fork change. Admission and eviction use the same lock. A hit retains an
    // immutable snapshot while the file is read, never holding that lock during I/O.
    private let storage = Mutex(Storage())
    private let budget: Int
    // Only assigned at creation and cancelled on deinit. Dispatch serializes delivery.
    private let pressure = DispatchSource.makeMemoryPressureSource(
        eventMask: [.warning, .critical],
        queue: .global(qos: .utility)
    )

    /// A zero limit preserves the original unlimited-cost behavior. A negative limit disables admission.
    public init(totalCostLimit: Int = defaultTotalCostLimit) {
        budget = totalCostLimit == 0 ? Int.max : max(0, totalCostLimit)
        pressure.setEventHandler { [weak self] in self?.removeAll() }
        pressure.activate()
    }

    deinit {
        pressure.cancel()
    }

    /// Estimated retained bytes including rendering commands, XML snapshots and URL keys.
    /// This excludes the caller's references and transient rendering allocations.
    public var currentCost: Int { storage.withLock { $0.cost } }

    /// Discard cached drawings. Existing copies held by a caller remain usable.
    public func removeAll() {
        let retired = storage.withLock { state in
            let entries = state.entries
            state = Storage()
            return entries
        }
        // Let images and command buffers deallocate outside of the lock.
        withExtendedLifetime(retired) {}
    }

    private func lookup(_ url: URL) -> Entry? {
        storage.withLock { $0.lookup(url) }
    }

    /// Explicitly inserted values are caller-managed. Automatically cached files must still match on disk.
    public func svg(fileURL: URL) -> SVG? {
        guard let entry = lookup(fileURL) else { return nil }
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
        guard let entry = lookup(fileURL), source == entry.source else { return nil }
        return entry.value
    }

    func setSVG(_ svg: SVG, for fileURL: URL, source: Source?) {
        let snapshot = (source?.data.count ?? 0).addingReportingOverflow(fileURL.absoluteString.utf8.count)
        let cost = svg.retainedByteCost.addingReportingOverflow(snapshot.partialValue)
        let bytes = snapshot.overflow || cost.overflow ? nil : cost.partialValue
        let retired = storage.withLock { state in
            state.insert(Entry(value: svg, source: source), key: fileURL, bytes: bytes, limit: budget)
        }
        withExtendedLifetime(retired) {}
    }

    private struct Entry: Sendable {
        let value: SVG
        let source: Source?
    }

    /// The dictionary owns each value once. URL links avoid cycles and recursive teardown.
    private struct Storage {
        struct Item {
            let entry: Entry
            let bytes: Int
            var older: URL?
            var newer: URL?
        }

        var entries: [URL: Item] = [:]
        var oldest: URL?
        var newest: URL?
        var cost = 0

        mutating func lookup(_ key: URL) -> Entry? {
            guard let item = entries[key] else { return nil }
            if key != newest {
                unlink(item)
                append(item.entry, key: key, bytes: item.bytes)
            }
            return item.entry
        }

        mutating func insert(_ entry: Entry, key: URL, bytes: Int?, limit: Int) -> [Entry] {
            var retired = [Entry]()
            if let previous = remove(key) { retired.append(previous) }
            // An oversize replacement must invalidate the old value without evicting unrelated files.
            guard let bytes, bytes >= 0, bytes <= limit else { return retired }
            while cost > limit - bytes, let first = oldest, let removed = remove(first) {
                retired.append(removed)
            }
            append(entry, key: key, bytes: bytes)
            cost += bytes
            return retired
        }

        private mutating func remove(_ key: URL) -> Entry? {
            guard let item = entries.removeValue(forKey: key) else { return nil }
            cost -= item.bytes
            unlink(item)
            return item.entry
        }

        private mutating func unlink(_ item: Item) {
            if let older = item.older { entries[older]?.newer = item.newer } else { oldest = item.newer }
            if let newer = item.newer { entries[newer]?.older = item.older } else { newest = item.older }
        }

        private mutating func append(_ entry: Entry, key: URL, bytes: Int) {
            entries[key] = Item(entry: entry, bytes: bytes, older: newest, newer: nil)
            if let newest { entries[newest]?.newer = key } else { oldest = key }
            newest = key
        }
    }

    /// Retain one immutable snapshot per URL. A concurrent replacement can cause a cache miss, never a stale hit.
    struct Source: Equatable, Sendable {
        let options: SVG.Options
        let viewport: CGSize?
        let data: Data

        init(fileURL url: URL, options: SVG.Options, viewport: CGSize?) throws {
            self.options = options
            self.viewport = viewport
            // SwiftDraw fork change. Share the bounded regular-file reader with all XML entry points.
            self.data = try SVGExecution.run(limits: .default) {
                try SVGLocalFile.contents(of: url)
            }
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
