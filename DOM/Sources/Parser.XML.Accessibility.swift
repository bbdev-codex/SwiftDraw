// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

/// Indexed access avoids copying child lists or flattening unrelated parts of a drawing.
package struct SVGMetadataSource<Element> {
    package enum Child {
        case text(String)
        case element(Element)
        case ignored
    }

    let name: (Element) -> String
    let attribute: (Element, String) -> String?
    let child: (Element, Int) -> Child?

    package init(
        name: @escaping (Element) -> String,
        attribute: @escaping (Element, String) -> String?,
        child: @escaping (Element, Int) -> Child?
    ) {
        self.name = name
        self.attribute = attribute
        self.child = child
    }

    fileprivate func isTextContainer(_ element: Element) -> Bool {
        switch name(element) {
        case "text", "tspan", "textPath", "a": true
        default: false
        }
    }

    fileprivate func isHidden(_ element: Element) -> Bool {
        let visibility = attribute(element, "visibility")
        return attribute(element, "aria-hidden") == "true" || attribute(element, "display") == "none"
            || visibility == "hidden" || visibility == "collapse"
    }
}

extension SVGMetadataSource where Element == XML.Element {
    static var xml: Self {
        Self(name: { $0.name }, attribute: { $0.attributes[$1] }) { element, index in
            guard index < element.nodes.count else { return nil }
            switch element.nodes[index] {
            case .element(let child): return .element(child)
            case .text(let text): return .text(text)
            }
        }
    }
}

/// A static subset of SVG-AAM and AccName 1.2 for an image's outer SVG. Collect targets
/// during the graphics index pass. Never follow other IDREFs, links, CSS or resource URLs.
struct SVGRootMetadata<Element> {
    // XML matches code points exactly. String keys would merge composed and decomposed IDs.
    private typealias ID = [UInt8]
    private var labels = [ID]()
    private var descriptions = [ID]()
    private var pending = Set<ID>()
    private var lengths = Set<Int>()
    private var targets = [ID: (node: Element, isRoot: Bool)]()
    var needsTargets: Bool { !pending.isEmpty }

    mutating func readReferences(in root: Element, using source: SVGMetadataSource<Element>) throws {
        labels = try Self.references(source.attribute(root, "aria-labelledby"))
        descriptions = try Self.references(source.attribute(root, "aria-describedby"))
        pending = Set(labels + descriptions)
        for id in pending { lengths.insert(id.count) }
    }

    mutating func record(_ id: String, element: Element, isRoot: Bool, excluded: Bool) throws {
        guard !pending.isEmpty, lengths.contains(id.utf8.count) else { return }
        try SVGResourceBudget.charge(.work, id.utf8.count)
        let key = ID(id.utf8)
        if pending.remove(key) != nil, !excluded { targets[key] = (element, isRoot) }
    }

    private static func references(_ raw: String?) throws -> [ID] {
        // Never split an arbitrarily long attribute or mistake a truncated token for another ID.
        guard let raw else { return [] }
        let length = raw.utf8.prefix(16_385).count
        guard length <= 16_384 else { return [] }
        try SVGResourceBudget.charge(.work, length)
        let tokens = raw.unicodeScalars.split(maxSplits: 64) { scalar in
            switch scalar.value {
            case 9, 10, 12, 13, 32: true
            default: false
            }
        }
        return tokens.prefix(64).map { ID(String($0).utf8) }
    }

    func resolve(
        _ root: Element,
        using source: SVGMetadataSource<Element>,
        title: String?,
        description: String?
    ) throws -> (title: String?, label: String?, description: String?) {
        func plain(_ input: String?) throws -> String? {
            guard let input else { return nil }
            let prefix = String(input.unicodeScalars.prefix(4_096))
            try SVGResourceBudget.charge(.work, prefix.utf8.count)
            let value = prefix.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return value.isEmpty ? nil : value
        }
        let documentTitle = try plain(title)
        func from(_ ids: [ID]) throws -> String? {
            guard !ids.isEmpty else { return nil }
            var text = FlatText()
            var seen = Set<ID>()
            for id in ids {
                guard text.hasSpace else { break }
                guard seen.insert(id).inserted else { continue }
                try SVGResourceBudget.charge(.references, 1)
                guard let (target, isRoot) = targets[id], source.name(target) != "foreignObject" else { continue }
                text.separate()
                // A self-reference uses the root's own aria-label or title, without walking the artwork.
                if try text.append(source.attribute(target, "aria-label"), trimmed: true) { continue }
                if isRoot {
                    try text.append(documentTitle)
                } else {
                    try text.appendAlternative(of: target, using: source)
                }
            }
            return text.value
        }
        let label = try from(labels) ?? plain(source.attribute(root, "aria-label")) ?? documentTitle
        func distinct(_ detail: String?) -> String? { detail == label ? nil : detail }
        let detail =
            try distinct(from(descriptions))
            ?? distinct(plain(source.attribute(root, "aria-description")))
            ?? plain(description)
        return (documentTitle, label, detail)
    }

    private struct FlatText {
        private var text = ""
        private var pendingSpace = false
        private var capacity = 4_096
        private var inputLeft = 16_384
        private var nodesLeft = 8_192
        private var titleSearchLeft = 8_192
        var value: String? { text.isEmpty ? nil : text }
        var hasSpace: Bool { capacity > (pendingSpace ? 1 : 0) && inputLeft > 0 }

        mutating func separate() {
            pendingSpace = !text.isEmpty
        }

        /// Keep runs of inline text together. Spaces between IDREFs count towards the same
        /// output limit as text and normalized whitespace. A trailing separator is never emitted.
        @discardableResult
        mutating func append(_ input: String?, trimmed: Bool = false) throws -> Bool {
            guard let input, hasSpace else { return false }
            let scalars = input.unicodeScalars.prefix(inputLeft)
            let count = scalars.count
            try SVGResourceBudget.charge(.work, count)
            inputLeft -= count
            let start = capacity
            for scalar in scalars {
                if scalar.properties.isWhitespace {
                    if trimmed, start == capacity { continue }
                    separate()
                    continue
                }
                if pendingSpace {
                    guard capacity > 1 else { break }
                    text.append(" ")
                    capacity -= 1
                    pendingSpace = false
                }
                text.unicodeScalars.append(scalar)
                capacity -= 1
                if capacity == 0 { break }
            }
            if trimmed, start != capacity { pendingSpace = false }
            return start != capacity
        }

        mutating func appendAlternative(of target: Element, using source: SVGMetadataSource<Element>) throws {
            let kind = source.name(target)
            if kind == "title" || kind == "desc" {
                try appendDirectText(of: target, using: source)
                return
            }
            var index = 0
            // Reserve a separate pass for text. A long target without a title can still
            // supply useful words at the start of its first child.
            while titleSearchLeft > 0, let child = source.child(target, index) {
                try SVGResourceBudget.charge(.work, 1)
                titleSearchLeft -= 1
                index += 1
                guard case .element(let item) = child, source.name(item) == "title" else { continue }
                let start = capacity
                try appendDirectText(of: item, using: source)
                if start != capacity { return }
                break
            }
            guard source.isTextContainer(target) else { return }
            // A directly referenced hidden element contributes its subtree. Do not flatten the
            // entire graphic, including definitions, script/style bodies or foreign namespaces.
            let hidden = source.isHidden(target)
            var levels = [(target, 0)]
            while hasSpace, nodesLeft > 0, let (parent, index) = levels.popLast() {
                guard let node = source.child(parent, index) else { continue }
                try visit()
                levels.append((parent, index + 1))
                switch node {
                case .ignored: break
                case .text(let run):
                    try append(run)
                case .element(let child):
                    guard source.isTextContainer(child), hidden || !source.isHidden(child) else { continue }
                    if try append(source.attribute(child, "aria-label"), trimmed: true) { continue }
                    levels.append((child, 0))
                }
            }
        }

        private mutating func visit() throws {
            try SVGResourceBudget.charge(.work, 1)
            nodesLeft -= 1
        }

        private mutating func appendDirectText(of target: Element, using source: SVGMetadataSource<Element>) throws {
            var index = 0
            while hasSpace, nodesLeft > 0, let child = source.child(target, index) {
                try visit()
                index += 1
                if case .text(let run) = child { try append(run) }
            }
        }
    }
}

/// A caller that already parsed SVG as part of HTML can supply the same nodes without
/// serializing or parsing them again. With IDREFs, check the depth and size of all
/// potential targets including their children before extracting any referenced text.
extension SVGMetadataSource {
    package func read(_ root: Element) throws -> (title: String?, label: String?, description: String?) {
        guard name(root) == "svg" else { return (nil, nil, nil) }
        func checkDepth(_ depth: Int) throws {
            if !SVGResourceBudget.allows(.depth, depth) { try SVGResourceBudget.check() }
        }
        try checkDepth(1)
        try SVGResourceBudget.charge(.elements, 1)
        var metadata = SVGRootMetadata<Element>()
        try metadata.readReferences(in: root, using: self)
        if let id = attribute(root, "id") {
            try metadata.record(id, element: root, isRoot: true, excluded: false)
        }
        let search = metadata.needsTargets
        var title: Element?
        var description: Element?
        var stack = [(root, 0, false)]
        while let (parent, index, excluded) = stack.popLast() {
            guard let entry = child(parent, index) else { continue }
            try SVGResourceBudget.charge(.work, 1)
            let atRoot = stack.isEmpty
            stack.append((parent, index + 1, excluded))
            guard case .element(let item) = entry else { continue }
            try checkDepth(stack.count + 1)
            try SVGResourceBudget.charge(.elements, 1)
            let kind = name(item)
            if atRoot {
                if title == nil, kind == "title" { title = item }
                if description == nil, kind == "desc" { description = item }
            }
            guard search else { continue }
            let disallowed = excluded || kind == "script" || kind == "style"
            if metadata.needsTargets, let id = attribute(item, "id") {
                try metadata.record(id, element: item, isRoot: false, excluded: disallowed)
            }
            if kind != "foreignObject" {
                stack.append((item, 0, disallowed))
            }
        }

        func directText(_ element: Element?) throws -> String? {
            guard let element else { return nil }
            var text = ""
            var index = 0
            var remaining = 4_096
            while remaining > 0, let node = child(element, index) {
                try SVGResourceBudget.charge(.work, 1)
                index += 1
                if case .text(let run) = node {
                    let part = run.unicodeScalars.prefix(remaining)
                    text.unicodeScalars.append(contentsOf: part)
                    remaining -= part.count
                }
            }
            return text
        }
        return try metadata.resolve(
            root,
            using: self,
            title: directText(title),
            description: directText(description)
        )
    }
}
