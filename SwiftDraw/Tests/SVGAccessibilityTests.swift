// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

@testable import SwiftDraw

struct SVGAccessibilityTests {
    private let xml = """
        <svg width="72" height="20" aria-labelledby="badge" aria-description="All 18 passed">
          <title>CI</title>
          <text id="badge" x="4" y="15">Build passed</text>
        </svg>
        """

    @Test
    func metadataSurvivesGeometryChangesOnEveryPlatform() throws {
        let dom = try DOM.SVG.parse(data: Data(xml.utf8))
        let svg = SVG(dom: dom, options: .default).scaled(2).expanded(3)
        #expect(svg.title == "CI")
        #expect(svg.accessibilityLabel == "Build passed")
        #expect(svg.accessibilityDescription == "All 18 passed")
    }

    @Test
    func anAlreadyParsedTreeAndAnXMLFileProduceTheSameText() throws {
        // Node 3 is a comment. Node 5 is an excluded foreign subtree.
        let attrs = [
            0: ["aria-labelledby": "b ignored a", "aria-describedby": "note", "aria-label": "Alternate"],
            4: ["id": "a"],
            5: ["id": "ignored"],
            6: ["id": "b"],
            7: ["id": "note"],
        ]
        let tags = ["svg", "title", "desc", "", "text", "foreignObject", "text", "desc", "tspan"]
        let children: [Int: [SVG.AccessibilityText.Child<Int>]] = [
            0: [.element(1), .element(2), .ignored, .element(4), .element(5), .element(6), .element(7)],
            1: [.text("C"), .text("I")],
            2: [.text("Fallback")],
            4: [.text("pa"), .element(8)],
            5: [.text("Hidden")],
            6: [.text("Build")],
            7: [.text("All 18 passed")],
            8: [.text("ssed")],
        ]
        let read = try SVG.AccessibilityText(
            in: 0,
            name: { tags[$0] },
            attribute: { attrs[$0]?[$1] }
        ) { id, index in
            guard let items = children[id], index < items.count else { return nil }
            return items[index]
        }
        let document = """
            <svg width="72" height="20" aria-labelledby="b ignored a" aria-describedby="note" aria-label="Alternate">
              <title>CI</title><desc>Fallback</desc><!-- excluded -->
              <text id="a">pa<tspan>ssed</tspan></text>
              <foreignObject id="ignored" width="1" height="1">Hidden</foreignObject>
              <text id="b">Build</text><desc id="note">All 18 passed</desc>
            </svg>
            """
        let image = SVG(dom: try DOM.SVG.parse(data: Data(document.utf8)), options: .default)
        #expect(read.title == image.title)
        #expect(read.label == image.accessibilityLabel)
        #expect(read.description == image.accessibilityDescription)
        #expect(read.label == "Build passed")
        #expect(read.description == "All 18 passed")
    }

    @Test
    func theTreeReaderBoundsCyclesAndNeverVisitsUnlabelledDescendants() throws {
        var limits = SVG.Limits.untrusted
        limits.maxDepth = 3
        func read(_ references: String?) throws -> SVG.AccessibilityText {
            try SVG.AccessibilityText(
                in: 0,
                limits: limits,
                name: { $0 == 0 ? "svg" : "text" },
                attribute: { id, key in
                    if id == 0 { return key == "aria-labelledby" ? references : nil }
                    return key == "id" ? "target" : nil
                },
                childAt: { _, i in i == 0 ? .element(1) : nil }
            )
        }
        let unused = try read(nil)
        #expect(unused.label == nil)
        for id in ["missing", "target"] {
            #expect(throws: SVG.LimitError(resource: .depth, limit: 3)) {
                try read(id)
            }
        }
        limits.maxDepth = 1
        #expect(throws: SVG.LimitError(resource: .depth, limit: 1)) {
            try read(nil)
        }
    }

    @Test
    func theTreeReaderChargesUnusableNodesAndReferenceLists() throws {
        func read(_ limits: SVG.Limits, count: Int) throws -> SVG.AccessibilityText {
            try SVG.AccessibilityText(
                in: 0,
                limits: limits,
                name: { _ in "svg" },
                attribute: { _, key in key == "aria-labelledby" ? "a a b" : nil },
                childAt: { _, i in i < count ? .ignored : nil }
            )
        }
        var limits = SVG.Limits.untrusted
        limits.maxWork = 50
        #expect(throws: SVG.LimitError(resource: .work, limit: 50)) { try read(limits, count: 100) }
        limits.maxReferences = 1
        #expect(throws: SVG.LimitError(resource: .references, limit: 1)) { try read(limits, count: 0) }
        limits.maxElements = 0
        #expect(throws: SVG.LimitError(resource: .elements, limit: 0)) { try read(limits, count: 0) }
    }

    @Test
    func candidateIDsSpendOnlyTheWorkOfPlausibleMatches() throws {
        var limits = SVG.Limits.untrusted
        limits.maxWork = 400
        func read(_ reference: String) throws -> SVG.AccessibilityText {
            let candidate = String(repeating: "x", count: 100)
            return try SVG.AccessibilityText(
                in: 0,
                limits: limits,
                name: { $0 == 0 ? "svg" : "text" },
                attribute: { node, key in
                    if node == 0 { return key == "aria-labelledby" ? reference : nil }
                    return key == "id" ? candidate : nil
                },
                childAt: { node, index in node == 0 && index < 20 ? .element(index + 1) : nil }
            )
        }
        let unrelated = try read("a")
        #expect(unrelated.label == nil)
        let similar = String(repeating: "y", count: 100)
        #expect(throws: SVG.LimitError(resource: .work, limit: 400)) {
            try read(similar)
        }
    }

    @Test
    func titleSearchCannotExhaustTheReferencedTextBudget() throws {
        let read = try SVG.AccessibilityText(
            in: 0,
            name: { $0 == 0 ? "svg" : "text" },
            attribute: { id, key in
                if id == 0 { return key == "aria-labelledby" ? "n" : nil }
                return key == "id" ? "n" : nil
            }
        ) { id, i in
            if id == 0 { return i == 0 ? .element(1) : nil }
            if i == 0 { return .text("Status") }
            return i < 8_192 ? .ignored : nil
        }
        #expect(read.label == "Status")
    }

    #if canImport(CoreGraphics)
    @Test
    func checkedLoadingChargesRetainedUTF8BytesForAnIndependentLabel() throws {
        let label = String(repeating: "Build passed ✓ ", count: 4) + "OK"
        let blank = try SVG(parsingXML: "<svg width='20' height='20'/>")
        let svg = try SVG(parsingXML: "<svg width='20' height='20' aria-label='\(label)'/>")
        #expect(svg.title == nil)
        #expect(svg.accessibilityLabel == label)
        #expect(svg.retainedByteCost == blank.retainedByteCost + label.utf8.count)
    }
    #endif
}
