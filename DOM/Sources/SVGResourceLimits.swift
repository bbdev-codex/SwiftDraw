// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if !canImport(Darwin)
import Synchronization
#endif

/// Per-load and per-draw ceilings. A value of zero disables that resource. A negative value is treated as zero.
/// Host applications should also bound their own file reads and output bitmaps.
package struct SVGResourceLimits: Hashable, Sendable {
    package var maxInputBytes = 64 * 1024 * 1024
    /// Combined UTF-8 size of the decoded element names, attributes and character data.
    package var maxXMLBytes = 64 * 1024 * 1024
    package var maxElements = 100_000
    /// Includes wrappers from foreign namespaces. The root has depth one.
    package var maxDepth = 512
    /// Nested viewports, switches, symbols and text spans use recursive processing, unlike ordinary groups.
    package var maxRecursiveDepth = 16
    /// Compound selectors in a chain that is matched from right to left.
    package var maxSelectorDepth = 32
    /// Longest side of the root viewport in user units. This is independent of the raster resolution.
    package var maxDimension = 16_777_216
    /// Parsed geometry, extra curve subdivisions for text and stroking, and estimated dash components.
    package var maxPathSegments = 1_000_000
    package var maxReferences = 20_000
    package var maxReferenceDepth = 16
    package var maxLayers = 200_000
    package var maxCommands = 1_000_000
    /// Decoded data URL bytes accumulated across embedded images and fonts.
    package var maxEmbeddedBytes = 48 * 1024 * 1024
    /// Aggregate first-frame pixel count of the embedded raster images submitted for decoding.
    package var maxImagePixels = 32 * 1024 * 1024
    /// Estimated aggregate image bytes, accounting for channel depth and row alignment before decoding.
    package var maxDecodedImageBytes = 128 * 1024 * 1024
    /// Aggregate uncompressed font bytes, checked before expanding WOFF or WOFF2 data.
    package var maxFontBytes = 32 * 1024 * 1024
    /// Maximum pixel count of the SVG output area intersected with the caller's clip.
    package var maxOutputPixels = 128 * 1024 * 1024
    /// Pixel budget for intermediate drawing surfaces. Filter accounting includes concurrent primitive buffers.
    package var maxSurfacePixels = 64 * 1024 * 1024
    /// Upper bound on pixel operations in filters, weighted by the primitive's cost.
    package var maxFilterWork = 512 * 1024 * 1024
    /// Optional linear shrink factor for filter buffers under resource pressure.
    package var maxFilterDownsamplingFactor = 1
    /// Work units for parsing, expansion and drawing. Units are implementation-dependent, independent of CPU speed.
    package var maxWork = 32_000_000

    package init() {}

    package static let `default` = Self()

    /// Smaller, opt-in ceilings for viewers and other applications displaying images supplied by third parties.
    package static let untrusted: Self = {
        var limits = Self()
        limits.maxInputBytes = 32 * 1024 * 1024
        limits.maxXMLBytes = 32 * 1024 * 1024
        limits.maxElements = 24_000
        limits.maxDepth = 96
        limits.maxDimension = 1_048_576
        limits.maxPathSegments = 250_000
        limits.maxReferences = 8_000
        limits.maxLayers = 40_000
        limits.maxCommands = 250_000
        limits.maxEmbeddedBytes = 16 * 1024 * 1024
        limits.maxImagePixels = 12 * 1024 * 1024
        limits.maxDecodedImageBytes = 48 * 1024 * 1024
        limits.maxFontBytes = 8 * 1024 * 1024
        limits.maxOutputPixels = 24 * 1024 * 1024
        limits.maxSurfacePixels = 16 * 1024 * 1024
        limits.maxFilterWork = 64 * 1024 * 1024
        limits.maxWork = 8_000_000
        return limits
    }()
}

/// The first limit exceeded during a checked operation, without any source data in the error.
package struct SVGResourceLimitError: Error, Equatable, Sendable {
    package enum Resource: String, Hashable, Sendable {
        case inputBytes, xmlBytes, elements, depth, recursiveDepth, selectorDepth, dimension, pathSegments
        case references, referenceDepth
        case layers, commands, embeddedBytes, imagePixels, imageBytes, fontBytes, outputPixels, surfacePixels
        case filterWork, work
    }

    package let resource: Resource
    package let limit: Int

    package init(resource: Resource, limit: Int) {
        self.resource = resource
        self.limit = limit
    }
}

extension SVGResourceLimits {
    package func limit(for resource: SVGResourceLimitError.Resource) -> Int {
        switch resource {
        case .inputBytes: maxInputBytes
        case .xmlBytes: maxXMLBytes
        case .elements: maxElements
        case .depth: min(maxDepth, 512)
        case .recursiveDepth: min(maxRecursiveDepth, 16)
        case .selectorDepth: min(maxSelectorDepth, 32)
        case .dimension: maxDimension
        case .pathSegments: maxPathSegments
        case .references: min(maxReferences, 20_000)
        case .referenceDepth: min(maxReferenceDepth, 16)
        case .layers: maxLayers
        case .commands: maxCommands
        case .embeddedBytes: maxEmbeddedBytes
        case .imagePixels: maxImagePixels
        case .imageBytes: maxDecodedImageBytes
        case .fontBytes: maxFontBytes
        case .outputPixels: maxOutputPixels
        case .surfacePixels: maxSurfacePixels
        case .filterWork: maxFilterWork
        case .work: maxWork
        }
    }
}

/// A single budget follows the synchronous parser, layer builder and renderer through callback-based APIs.
/// Keeping the first failure here prevents tolerant XML parsing or an optional renderer callback swallowing it.
/// Concurrent operations have independent budgets. A nested call also charges every enclosing operation.
package final class SVGResourceBudget: Sendable {
    package typealias Resource = SVGResourceLimitError.Resource

    private struct State: Sendable {
        var used: [Resource: Int] = [:]
        var failure: SVGResourceLimitError?
    }

    @TaskLocal package static var current: SVGResourceBudget?

    package let limits: SVGResourceLimits
    private let parent: SVGResourceBudget?
    private let state = Mutex(State())

    private init(limits: SVGResourceLimits, parent: SVGResourceBudget?) {
        self.limits = limits
        self.parent = parent
    }

    package static func run<Result>(
        configuration limits: SVGResourceLimits,
        _ body: () throws -> Result
    ) throws -> Result {
        let budget = SVGResourceBudget(limits: limits, parent: current)
        return try $current.withValue(budget) {
            try check()
            do {
                let result = try body()
                try check()
                return result
            } catch {
                // A limit can abort an underlying parser, which then reports an unrelated syntax error.
                try check()
                throw error
            }
        }
    }

    package static func check() throws {
        try Task.checkCancellation()
        var scope = current
        while let budget = scope {
            if let error = budget.state.withLock({ $0.failure }) { throw error }
            scope = budget.parent
        }
    }

    /// Account for work in a nonthrowing callback. Return immediately on false. The caller of run will get the error.
    package static func spend(_ units: Int = 1) -> Bool {
        consume(.work, units)
    }

    /// The throwing counterpart to consume, for parser functions which can propagate errors directly.
    package static func charge(_ resource: Resource, _ amount: Int) throws {
        if !consume(resource, amount) { try check() }
    }

    /// Keep the reservation alive as long as the corresponding intermediate surface. Sibling layers
    /// reuse capacity, while nested filters, opacity groups and masks share one peak allowance.
    package final class SurfaceReservation: Sendable {
        private let budget: SVGResourceBudget
        private let pixels: Int

        package init?(pixels: Int) {
            guard let current = SVGResourceBudget.current,
                SVGResourceBudget.consume(.surfacePixels, pixels)
            else { return nil }
            self.budget = current
            self.pixels = pixels
        }

        deinit {
            var scope: SVGResourceBudget? = budget
            while let owner = scope {
                owner.state.withLock { $0.used[.surfacePixels, default: 0] -= pixels }
                scope = owner.parent
            }
        }
    }

    package static func consume(_ resource: Resource, _ amount: Int) -> Bool {
        account(resource, amount, committing: true)
    }

    /// A non-binding estimate for choosing the resolution of optional intermediate buffers.
    /// The subsequent reservation is authoritative, including any concurrent changes.
    package static func remaining(_ resource: Resource) -> Int {
        var remaining = Int.max
        var scope = current
        while let budget = scope {
            let limit = max(0, budget.limits.limit(for: resource))
            let available = budget.state.withLock { state in
                state.failure == nil ? limit - state.used[resource, default: 0] : 0
            }
            remaining = min(remaining, available)
            scope = budget.parent
        }
        return remaining
    }

    /// A size check before a file allocation must include bytes already parsed in enclosing
    /// scopes. Leave the charge to XML parsing, so a file and equivalent Data have the same cost.
    package static func checkInputSize(_ size: Int, appending bytes: Int = 0) throws {
        let total = size.addingReportingOverflow(bytes)
        let amount = total.overflow ? -1 : total.partialValue
        guard current != nil else {
            try Task.checkCancellation()
            let limit = SVGResourceLimits.default.maxInputBytes
            guard amount >= 0, amount <= limit else {
                throw SVGResourceLimitError(resource: .inputBytes, limit: limit)
            }
            return
        }
        if !account(.inputBytes, amount, committing: false) { try check() }
    }

    private static func account(_ resource: Resource, _ amount: Int, committing: Bool) -> Bool {
        guard !Task.isCancelled else { return false }
        var scope = current
        while let budget = scope {
            let limit = max(0, budget.limits.limit(for: resource))
            let accepted = budget.state.withLock { state -> Bool in
                guard state.failure == nil else { return false }
                let used = state.used[resource, default: 0]
                guard amount >= 0, amount <= limit - used else {
                    state.failure = SVGResourceLimitError(resource: resource, limit: limit)
                    return false
                }
                if committing { state.used[resource] = used + amount }
                return true
            }
            guard accepted else { return false }
            scope = budget.parent
        }
        return true
    }

    /// Compare a peak such as nesting depth or viewport length, without adding it to a running total.
    package static func allows(_ resource: Resource, _ value: Int) -> Bool {
        var scope = current
        while let budget = scope {
            let limit = max(0, budget.limits.limit(for: resource))
            if value < 0 || value > limit {
                budget.state.withLock { state in
                    if state.failure == nil {
                        state.failure = SVGResourceLimitError(resource: resource, limit: limit)
                    }
                }
                return false
            }
            scope = budget.parent
        }
        return !Task.isCancelled
    }
}
