// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

extension XMLParser {

    /// The attributes that the `animate`, `animateTransform` and `set` elements within an element leave in place
    /// (SVG Animations 2 §2). As with CSS animations, one that ends counts when `fill="freeze"` keeps its last
    /// value. One without an end only supplies a value where the element has none, and is drawn as it starts.
    static func settledAttributes(of element: XML.Element) -> [String: String] {
        var result = [String: String]()
        for child in element.animations {
            guard SVGResourceBudget.spend(32),
                let name = child.attributes["attributeName"],
                child.attributes["href"] == nil, child.attributes["xlink:href"] == nil
            else { continue }
            let base = result[name] ?? element.attributes[name]
            result[name] = AnimationElement(child).settledValue(replacing: base) ?? result[name]
        }
        return result
    }
}

private struct AnimationElement {

    private let name: String
    private let attributes: [String: String]

    init(_ element: XML.Element) {
        self.name = element.name
        self.attributes = element.attributes
    }

    private enum End { case never, frozen, removed }

    func settledValue(replacing base: String?) -> String? {
        let isSum = attributes["additive"] == "sum"
        guard attributes["accumulate"] != "sum", attributes["end"] == nil else { return nil }
        let value: String?
        switch end {
        case .frozen:
            guard begins(atStart: false) else { return nil }
            value = values.last ?? attributes["to"]
        case .never:
            guard base?.isEmpty != false, begins(atStart: true) else { return nil }
            value = values.first ?? attributes["from"]
        case .removed:
            return nil
        }
        guard let value else { return nil }
        guard name == "animateTransform" else { return isSum ? nil : value }
        let transform = "\(attributes["type"] ?? "translate")(\(value))"
        return isSum ? "\(base ?? "") \(transform)" : transform
    }

    private var values: [String] {
        guard name != "set", let list = attributes["values"], SVGResourceBudget.spend(list.utf8.count / 4) else {
            return []
        }
        return list.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var end: End {
        let lasts = attributes["fill"] == "freeze"
        guard let duration = attributes["dur"].flatMap(Self.seconds) else {
            // without a duration a value is set for good, but nothing moves
            return name == "set" ? .frozen : .never
        }
        guard attributes["repeatDur"] == nil else {
            return attributes["repeatDur"] == "indefinite" ? .never : .removed
        }
        switch attributes["repeatCount"] {
        case "indefinite": return .never
        case let count?:
            // part of an iteration ends between two values
            guard let count = Double(count), count > 0, count == count.rounded() else { return .removed }
        case nil: break
        }
        return lasts && duration > 0 ? .frozen : .removed
    }

    /// Whether it begins without an event, and then whether it has begun when the document loads
    private func begins(atStart: Bool) -> Bool {
        guard let begin = attributes["begin"] else { return true }
        return begin.split(separator: ";").contains { time in
            let time = time.trimmingCharacters(in: .whitespacesAndNewlines)
            if let offset = Self.seconds(time) { return !atStart || offset <= 0 }
            return !atStart && (time.contains(".end") || time.contains(".begin"))
        }
    }

    /// `1.5s`, `200ms`, `0` or `00:01:30`
    private static func seconds(_ time: String) -> Double? {
        if time.contains(":") {
            let parts = time.split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
            return parts.count > 3
                ? nil : parts.reduce(0) { total, part in total.flatMap { t in part.map { t * 60 + $0 } } }
        }
        for (unit, factor) in [("ms", 0.001), ("min", 60), ("s", 1), ("h", 3600), ("", 1)] where time.hasSuffix(unit) {
            return Double(time.dropLast(unit.count)).map { $0 * factor }
        }
        return nil
    }
}
