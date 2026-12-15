// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import SwiftDrawDOM

public extension SVG.Diagnostic {
    /// A stable, source-free identifier. The original diagnostic can contain document text,
    /// including arbitrary element names. Prefer these codes for metrics and logging.
    enum Code: String, Sendable, Hashable, CaseIterable {
        case information, warning, error, missingContent, unsupportedElement, invalidElement
    }

    var code: Code {
        switch self {
        case .information: .information
        case .warning: .warning
        case .error: .error
        case .missingContent: .missingContent
        case .unsupportedElement: .unsupportedElement
        case .invalidElement: .invalidElement
        }
    }

    /// A recoverable error permits parsing to continue. A failed load or checked draw throws.
    var level: Log.Level {
        switch self {
        case .information: .info
        case .warning, .unsupportedElement: .warning
        case .error, .missingContent, .invalidElement: .error
        }
    }
}

public extension SVG {
    /// Whether the rendered command list contains a painting operation. A reader can check this
    /// after an element was rejected to decide whether to try an alternate image.
    ///
    /// A valid SVG can be empty. Conversely, a command may be transparent, clipped or outside
    /// the viewport. This check neither rasterizes the drawing nor establishes pixel visibility.
    var hasDrawingCommands: Bool {
        commands.contains { command in
            switch command {
            case .fill, .stroke, .draw, .drawLinearGradient, .drawRadialGradient, .popFilterLayer:
                // A filter can supply its own pixels, for example through feFlood.
                true
            default:
                false
            }
        }
    }

    /// Bounded, thread-safe accounting for a load. No input text, URLs or per-event history
    /// are retained. Use one instance per operation to keep concurrent documents separate.
    ///
    ///     let counts = SVG.DiagnosticCounts()
    ///     let image = try SVG(parsing: data, limits: .untrusted, diagnostics: counts.record)
    ///     if counts[.missingContent] != 0 { /* consider an alternate source */ }
    final class DiagnosticCounts: Sendable {
        private let storage = Mutex([Diagnostic.Code: Int]())

        public init() {}

        public func record(_ diagnostic: Diagnostic) {
            storage.withLock { counts in
                let code = diagnostic.code
                let prior = counts[code] ?? 0
                if prior < Int.max { counts[code] = prior + 1 }
            }
        }

        /// The number of occurrences observed so far. Unseen codes return zero.
        public subscript(_ code: Diagnostic.Code) -> Int {
            storage.withLock { $0[code] ?? 0 }
        }

        /// A consistent snapshot containing only the codes that have occurred.
        public var counts: [Diagnostic.Code: Int] { storage.copy() }
    }
}
#endif
