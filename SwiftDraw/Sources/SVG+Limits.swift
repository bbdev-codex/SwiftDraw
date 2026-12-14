// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

public import SwiftDrawDOM

public extension SVG {
    /// Configure limits for checked decoding and rendering. Use .untrusted when displaying third-party data.
    typealias Limits = SVGResourceLimits
    typealias LimitError = SVGResourceLimitError
}

typealias SVGExecution = SVGResourceBudget
