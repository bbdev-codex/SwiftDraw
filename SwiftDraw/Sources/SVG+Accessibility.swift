// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

public extension SVG {
    /// Read static accessibility metadata from an SVG subtree that the caller has already
    /// parsed, for example in an HTML reader. This performs no layout, drawing or I/O.
    struct AccessibilityText: Hashable, Sendable {
        public let title: String?
        public let label: String?
        public let description: String?

        /// A single child in document order. Skip comments and non-SVG subtrees with `ignored`.
        public enum Child<Element> {
            case element(Element)
            case text(String)
            case ignored
        }

        /// Supply the local name and attributes of SVG elements, and indexed access to
        /// their children. Return nil after the last child. Accessors must be stable and
        /// bounded. Parsing and resource limits on the original markup remain the caller's
        /// responsibility. The scan observes element, depth, reference and work limits.
        public init<Element>(
            in root: Element,
            limits: SVG.Limits = .untrusted,
            name: @escaping (Element) -> String,
            attribute: @escaping (Element, String) -> String?,
            childAt: @escaping (Element, Int) -> Child<Element>?
        ) throws {
            let tree = SVGMetadataSource<Element>(name: name, attribute: attribute) { element, index in
                switch childAt(element, index) {
                case .element(let item): return .element(item)
                case .text(let text): return .text(text)
                case .ignored: return .ignored
                case nil: return nil
                }
            }
            (title, label, description) = try SVGExecution.run(limits: limits) { try tree.read(root) }
        }
    }
}
