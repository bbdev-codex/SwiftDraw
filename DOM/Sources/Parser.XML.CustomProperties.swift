// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

extension XMLParser {
    /// CSS Custom Properties §2–3. An element inherits computed values, so a
    /// descendant shadowing --base cannot change a previously computed --alias.
    struct CustomProperties {
        // CSS names compare code points without normalization. String equality
        // would collapse distinct composed and decomposed spellings.
        private struct Name: Hashable {
            private let bytes: [UInt8]
            private let digest: Int

            init?(_ value: String) {
                let bytes = Array(value.utf8)
                guard bytes.count > 2, bytes.starts(with: "--".utf8), bytes.dropFirst(2).allSatisfy(isIdentifierByte)
                else { return nil }
                self.bytes = bytes
                self.digest = bytes.hashValue
            }

            // Resizing a child's dictionary rehashes every inherited key.
            // Pay for a long spelling only when reading the source, then
            // compare the exact bytes for equality, even on a hash collision.
            func hash(into hasher: inout Hasher) {
                hasher.combine(digest)
            }

            static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.digest == rhs.digest && lhs.bytes == rhs.bytes
            }
        }

        private var values = [Name: String]()

        // A descendant mutation copies the inherited storage, including
        // slots left vacant when a scope removed custom properties.
        var storageCapacity: Int { values.capacity }

        // Descendants that introduce no definitions share their parent's
        // complete computed environment, even when consuming variables.
        private(set) var scope: ObjectIdentifier?

        /// Checked loads share the caller's work ceiling. Some package tools
        /// call the DOM directly, so bound expansion in that case as well.
        final class Work {
            private var remaining = SVGResourceLimits.default.maxWork

            func spend(_ units: Int) -> Bool {
                if SVGResourceBudget.current != nil { return SVGResourceBudget.spend(units) }
                guard !Task.isCancelled, units <= remaining else {
                    remaining = 0
                    return false
                }
                remaining -= units
                return true
            }
        }

        static func usesVariables(_ value: String) -> Bool {
            value.utf8.contains(UInt8(ascii: "("))
                && value.range(of: "var(", options: [.literal, .caseInsensitive]) != nil
        }

        /// A malformed reference is a parse error. A well-formed reference
        /// to a missing or cyclic property wins the cascade, then computes to
        /// an invalid value unless its own fallback succeeds.
        func resolve(_ value: String, work: Work) -> (value: String?, computed: Bool)? {
            guard let expression = Expression(value, work: work) else { return nil }
            let computed = expression.parts.contains {
                if case .variable = $0 { return true }
                return false
            }
            if !computed { return (value, false) }
            return (expression.evaluate(in: values, work: work), true)
        }

        /// Rules arrive in ascending specificity and source order, then inline
        /// style. Only the winning definition can participate in a cycle.
        mutating func apply(_ rules: [[CSSDeclaration]], at element: XML.Element, work: Work) {
            var winners = [Name: CSSDeclaration]()
            for declarations in rules {
                for declaration in declarations where declaration.name.hasPrefix("--") {
                    guard work.spend(128 + declaration.name.utf8.count + declaration.value.utf8.count) else { return }
                    guard let key = Name(declaration.name), declaration.important || winners[key]?.important != true
                    else { continue }
                    winners[key] = declaration
                }
            }
            // Pay for the inherited dictionary only when copy-on-write will copy it.
            guard !winners.isEmpty, work.spend(64 * storageCapacity + 160 * winners.count) else { return }
            defer { compactSparseStorage(work: work) }
            scope = ObjectIdentifier(element)
            var pending = [Node]()
            var local = [Name: Int]()
            for (key, declaration) in winners {
                let value = declaration.value
                switch value.lowercased() {
                case "inherit", "unset", "revert", "revert-layer": continue
                case "initial": values[key] = nil
                default:
                    guard Self.usesVariables(value) else {
                        values[key] = value
                        continue
                    }
                    guard let expression = Expression(value, work: work) else {
                        values[key] = nil
                        continue
                    }
                    local[key] = pending.count
                    pending.append(Node(name: key, expression: expression))
                }
            }
            guard !pending.isEmpty else { return }
            for i in pending.indices {
                pending[i].edges = pending[i].expression.parts.compactMap {
                    if case .variable(let key, _, _) = $0 { return local[key] }
                    return nil
                }
            }
            compute(&pending, work: work)
        }

        /// Removing properties with initial or invalidating a cycle can
        /// leave a large table behind. Rebuild it once before caching this
        /// scope so subsequent sibling overrides copy only the live entries.
        private mutating func compactSparseStorage(work: Work) {
            guard storageCapacity >= 32, values.count <= storageCapacity / 4 else { return }
            guard work.spend(storageCapacity / 8 + 64 * values.count) else { return }
            var compact = [Name: String](minimumCapacity: values.count)
            for (name, value) in values { compact[name] = value }
            values = compact
        }

        private static func isIdentifierByte(_ byte: UInt8) -> Bool {
            switch byte {
            case 45, 48...57, 65...90, 95, 97...122, 128...255: true
            default: false
            }
        }

        static func needsSeparator(after left: UInt8?, before right: UInt8?) -> Bool {
            guard let left, let right else { return false }
            let endsToken = isIdentifierByte(left) || left == UInt8(ascii: ".") || left == UInt8(ascii: "#")
            let beginsToken =
                isIdentifierByte(right) || right == UInt8(ascii: ".") || right == UInt8(ascii: "%")
                || right == UInt8(ascii: "(")
            return endsToken && beginsToken
        }

        private struct Node {
            let name: Name
            let expression: Expression
            var edges = [Int]()
            var index = -1
            var low = -1
            var active = false
        }

        /// Iterative Tarjan traversal. Components finish in dependency order.
        /// Every member of a cycle is invalid, even when an edge is in an
        /// unused fallback. A consumer outside the cycle can still use its own
        /// fallback. Walking only the selected branches misses these cycles.
        private mutating func compute(_ nodes: inout [Node], work: Work) {
            var stack = [(node: Int, next: Int)]()
            var active = [Int]()
            var serial = 0

            func enter(_ i: Int) {
                nodes[i].index = serial
                nodes[i].low = serial
                nodes[i].active = true
                serial += 1
                active.append(i)
                stack.append((i, 0))
            }

            for root in nodes.indices where nodes[root].index == -1 {
                enter(root)
                while let (i, next) = stack.last {
                    guard work.spend(1) else { return }
                    if next < nodes[i].edges.count {
                        let child = nodes[i].edges[next]
                        stack[stack.count - 1].next += 1
                        if nodes[child].index == -1 {
                            enter(child)
                        } else if nodes[child].active {
                            nodes[i].low = min(nodes[i].low, nodes[child].index)
                        }
                        continue
                    }
                    stack.removeLast()
                    if let parent = stack.last?.node {
                        nodes[parent].low = min(nodes[parent].low, nodes[i].low)
                    }
                    guard nodes[i].low == nodes[i].index else { continue }
                    let cyclic = active.last != i || nodes[i].edges.contains(i)
                    while let member = active.popLast() {
                        nodes[member].active = false
                        let value = cyclic ? nil : nodes[member].expression.evaluate(in: values, work: work)
                        values[nodes[member].name] = value
                        if member == i { break }
                    }
                }
            }
        }

        /// Flatten var() and its fallback into operations with forward jumps.
        /// This keeps both nested fallback parsing and evaluation off the stack.
        private struct Expression {
            enum Part {
                case text(String)
                case variable(Name, fallback: Bool, resume: Int)
            }

            var parts = [Part]()

            init?(_ source: String, work: Work) {
                guard work.spend(32 + source.utf8.count) else { return nil }
                let bytes = Array(source.utf8)
                var depth = 0
                var start = 0
                var i = 0
                var quote: UInt8?
                var urlDepth: Int?
                var open = [(depth: Int, part: Int)]()

                func function(_ name: String) -> Bool {
                    let lower = i - name.utf8.count
                    guard lower >= 0,
                        lower == 0 || !isIdentifierByte(bytes[lower - 1]) && bytes[lower - 1] != UInt8(ascii: "#")
                    else { return false }
                    return zip(bytes[lower..<i], name.utf8).allSatisfy { $0 | 32 == $1 }
                }

                func flush(until end: Int) {
                    if end > start { parts.append(.text(String(decoding: bytes[start..<end], as: UTF8.self))) }
                }

                while i < bytes.count {
                    let c = bytes[i]
                    if c == UInt8(ascii: "\\") {
                        i += 2
                        continue
                    }
                    if c == quote {
                        quote = nil
                    } else if quote == nil {
                        if c == UInt8(ascii: "\"") || c == UInt8(ascii: "'") {
                            quote = c
                        } else if c == UInt8(ascii: "(") {
                            depth += 1
                            if urlDepth == nil, function("url") {
                                urlDepth = depth
                            } else if urlDepth == nil, function("var") {
                                guard work.spend(128) else { return nil }
                                flush(until: i - 3)
                                let argument = i + 1
                                i = argument
                                while i < bytes.count && bytes[i] != UInt8(ascii: ")") && bytes[i] != UInt8(ascii: ",")
                                { i += 1 }
                                guard i < bytes.count else { return nil }
                                let name = String(decoding: bytes[argument..<i], as: UTF8.self)
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                guard let key = Name(name) else { return nil }
                                let fallback = bytes[i] == UInt8(ascii: ",")
                                if fallback {
                                    open.append((depth, parts.count))
                                } else {
                                    depth -= 1
                                }
                                parts.append(.variable(key, fallback: fallback, resume: parts.count + 1))
                                start = i + 1
                            }
                        } else if c == UInt8(ascii: ")") {
                            if urlDepth == depth { urlDepth = nil }
                            if let frame = open.last, frame.depth == depth,
                                case .variable(let name, _, _) = parts[frame.part]
                            {
                                flush(until: i)
                                parts[frame.part] = .variable(name, fallback: true, resume: parts.count)
                                open.removeLast()
                                start = i + 1
                            }
                            depth = max(0, depth - 1)
                        }
                    }
                    i += 1
                }
                guard open.isEmpty else { return nil }
                flush(until: bytes.count)
            }

            func evaluate(in values: [Name: String], work: Work) -> String? {
                var output = ""
                var i = 0
                while i < parts.count {
                    let fragment: String
                    switch parts[i] {
                    case .text(let text):
                        fragment = text
                        i += 1
                    case .variable(let name, let fallback, let resume):
                        guard let replacement = values[name] else {
                            guard fallback else { return nil }
                            i += 1
                            continue
                        }
                        fragment = replacement
                        i = resume
                    }
                    guard work.spend(1 + fragment.utf8.count) else { return nil }
                    // Substitute tokens, never textually construct new units or
                    // function names across boundaries (e.g. var(--number)px).
                    if needsSeparator(after: output.utf8.last, before: fragment.utf8.first) {
                        output.append(" ")
                    }
                    output.append(fragment)
                }
                return output.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }
}
