// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

public extension SVG {
    /// Per-load and per-draw ceilings. Zero disables a resource and negative values are treated as zero.
    /// Also bound file reads and the memory used by the destination bitmap in the calling application.
    struct Limits: Hashable, Sendable {
        // Keep the public API in SwiftDraw, with one copy of the underlying policy.
        fileprivate var policy: SVGResourceLimits

        public init() {
            policy = .default
        }

        private init(_ policy: SVGResourceLimits) {
            self.policy = policy
        }

        public static let `default` = Self()
        /// Smaller ceilings for viewers displaying third-party images.
        public static let untrusted = Self(.untrusted)

        /// SVGZ counts both the compressed source and each expanded chunk against this total.
        public var maxInputBytes: Int {
            get { policy.maxInputBytes }
            set { policy.maxInputBytes = newValue }
        }

        /// Combined UTF-8 size of the decoded element names, attributes and character data.
        public var maxXMLBytes: Int {
            get { policy.maxXMLBytes }
            set { policy.maxXMLBytes = newValue }
        }

        public var maxElements: Int {
            get { policy.maxElements }
            set { policy.maxElements = newValue }
        }

        /// Includes wrappers from foreign namespaces. The root has depth one.
        public var maxDepth: Int {
            get { policy.maxDepth }
            set { policy.maxDepth = newValue }
        }

        /// Nested viewports, switches, symbols and text spans use recursive processing, unlike ordinary groups.
        public var maxRecursiveDepth: Int {
            get { policy.maxRecursiveDepth }
            set { policy.maxRecursiveDepth = newValue }
        }

        /// Compound selectors in a chain that is matched from right to left.
        public var maxSelectorDepth: Int {
            get { policy.maxSelectorDepth }
            set { policy.maxSelectorDepth = newValue }
        }

        /// Longest side of the root viewport in user units. This is independent of the raster resolution.
        public var maxDimension: Int {
            get { policy.maxDimension }
            set { policy.maxDimension = newValue }
        }

        /// Parsed geometry, extra curve subdivisions for text and stroking, and estimated dash components.
        public var maxPathSegments: Int {
            get { policy.maxPathSegments }
            set { policy.maxPathSegments = newValue }
        }

        public var maxReferences: Int {
            get { policy.maxReferences }
            set { policy.maxReferences = newValue }
        }

        public var maxReferenceDepth: Int {
            get { policy.maxReferenceDepth }
            set { policy.maxReferenceDepth = newValue }
        }

        public var maxLayers: Int {
            get { policy.maxLayers }
            set { policy.maxLayers = newValue }
        }

        public var maxCommands: Int {
            get { policy.maxCommands }
            set { policy.maxCommands = newValue }
        }

        /// Decoded data URL bytes accumulated across embedded images and fonts.
        public var maxEmbeddedBytes: Int {
            get { policy.maxEmbeddedBytes }
            set { policy.maxEmbeddedBytes = newValue }
        }

        /// Aggregate first-frame pixel count of the embedded raster images submitted for decoding.
        public var maxImagePixels: Int {
            get { policy.maxImagePixels }
            set { policy.maxImagePixels = newValue }
        }

        /// Estimated aggregate image bytes, accounting for channel depth and row alignment before decoding.
        public var maxDecodedImageBytes: Int {
            get { policy.maxDecodedImageBytes }
            set { policy.maxDecodedImageBytes = newValue }
        }

        /// Aggregate uncompressed font bytes, checked before expanding WOFF or WOFF2 data.
        public var maxFontBytes: Int {
            get { policy.maxFontBytes }
            set { policy.maxFontBytes = newValue }
        }

        /// Maximum pixel count of the SVG output area intersected with the caller's clip.
        public var maxOutputPixels: Int {
            get { policy.maxOutputPixels }
            set { policy.maxOutputPixels = newValue }
        }

        /// Pixel budget for intermediate drawing surfaces. Filter accounting includes concurrent primitive buffers.
        public var maxSurfacePixels: Int {
            get { policy.maxSurfacePixels }
            set { policy.maxSurfacePixels = newValue }
        }

        /// Upper bound on pixel operations in filters, weighted by the primitive's cost.
        public var maxFilterWork: Int {
            get { policy.maxFilterWork }
            set { policy.maxFilterWork = newValue }
        }

        /// How far a checked draw may reduce a filter's intermediate resolution to stay
        /// inside the work and surface limits. At one (the default) it may omit optional
        /// vector oversampling. A factor of four permits one sample per four destination
        /// pixels on each axis. Values below one act as one. Existing size caps still apply.
        /// The destination, unfiltered artwork and resource ceilings are unchanged.
        public var maxFilterDownsamplingFactor: Int {
            get { policy.maxFilterDownsamplingFactor }
            set { policy.maxFilterDownsamplingFactor = newValue }
        }

        /// Work units for parsing, expansion and drawing. Units are implementation-dependent, independent of CPU speed.
        public var maxWork: Int {
            get { policy.maxWork }
            set { policy.maxWork = newValue }
        }
    }

    /// The first limit exceeded in a checked operation. Contains no document data.
    struct LimitError: Error, Equatable, Sendable {
        public enum Resource: String, Hashable, Sendable {
            case inputBytes, xmlBytes, elements, depth, recursiveDepth, selectorDepth, dimension, pathSegments
            case references, referenceDepth
            case layers, commands, embeddedBytes, imagePixels, imageBytes, fontBytes, outputPixels, surfacePixels
            case filterWork, work
        }

        public let resource: Resource
        public let limit: Int

        public init(resource: Resource, limit: Int) {
            self.resource = resource
            self.limit = limit
        }

        fileprivate init(_ error: SVGResourceLimitError) {
            // An exhaustive conversion makes any new internal resource a compile-time decision.
            self.limit = error.limit
            self.resource =
                switch error.resource {
                case .inputBytes: .inputBytes
                case .xmlBytes: .xmlBytes
                case .elements: .elements
                case .depth: .depth
                case .recursiveDepth: .recursiveDepth
                case .selectorDepth: .selectorDepth
                case .dimension: .dimension
                case .pathSegments: .pathSegments
                case .references: .references
                case .referenceDepth: .referenceDepth
                case .layers: .layers
                case .commands: .commands
                case .embeddedBytes: .embeddedBytes
                case .imagePixels: .imagePixels
                case .imageBytes: .imageBytes
                case .fontBytes: .fontBytes
                case .outputPixels: .outputPixels
                case .surfacePixels: .surfacePixels
                case .filterWork: .filterWork
                case .work: .work
                }
        }
    }
}

typealias SVGExecution = SVGResourceBudget

extension SVGExecution {
    /// Only a parse needs a measurement engine. Drawing cached commands has no
    /// dependency on the font catalogs of other calls or documents.
    static func parsing<Result>(
        limits: SVG.Limits,
        options: SVG.Options = .default,
        _ body: () throws -> Result
    ) throws -> Result {
        // Keep the same media selection when generating code and symbol
        // variants, including embedded images expanded during layer building.
        let medium: DOM.StyleSheet.Medium = options.contains(.printMedia) ? .print : .screen
        let colorScheme: DOM.StyleSheet.ColorScheme = options.contains(.darkColorScheme) ? .dark : .light
        return try DOM.StyleSheet.$medium.withValue(medium) {
            try DOM.StyleSheet.$colorScheme.withValue(colorScheme) {
                #if canImport(CoreText) && canImport(CoreGraphics)
                return try DOM.DocumentLengths.$makeFonts.withValue({ LayerTree.Builder.DocumentFonts(styles: $0) }) {
                    try run(limits: limits, body)
                }
                #else
                return try run(limits: limits, body)
                #endif
            }
        }
    }

    static func run<Result>(limits: SVG.Limits, _ body: () throws -> Result) throws -> Result {
        do {
            return try run(configuration: limits.policy, body)
        } catch let error as SVGResourceLimitError {
            throw SVG.LimitError(error)
        }
    }
}
