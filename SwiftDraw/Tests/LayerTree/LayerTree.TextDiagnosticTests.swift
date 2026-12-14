// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if !canImport(Darwin)
import Synchronization
#endif

struct LayerTreeTextDiagnosticTests {
    private func diagnostics(for body: String, limits: SVGResourceLimits = .init()) throws -> [SVGDiagnostic] {
        let xml = "<svg width='80' height='20'>\(body)</svg>"
        let issues = Mutex([SVGDiagnostic]())
        try LogSink.$diagnostics.withValue({ issue in
            issues.withLock { $0.append(issue) }
        }) {
            try SVGResourceBudget.run(configuration: limits) {
                let svg = try DOM.SVG.parse(data: Data(xml.utf8))
                let builder = LayerTree.Builder(svg: svg)
                for case let text as DOM.Text in svg.childElements {
                    _ = builder.collectTextCharacters(for: text, with: .init())
                }
                #expect(issues.copy().isEmpty)
                _ = builder.makeLayer()
            }
        }
        return issues.copy()
    }

    @Test(
        arguments: [
            "<text display='none'><textPath>Hidden</textPath></text>",
            "<text display='none'><tref href='#lost'/></text>",
            "<g visibility='hidden'><text><tref href='#lost'/></text></g>",
            "<text><textPath visibility='hidden'>Hidden</textPath></text>",
            "<text><textPath><tspan display='none'>Hidden</tspan></textPath></text>",
            "<text><textPath href='#lost'><tspan visibility='hidden'>Hidden</tspan></textPath></text>",
            "<text><tspan display='none'><tref href='other.svg#lost'/></tspan></text>",
            "<style>.off { display: none }</style><text><textPath class='off'>Hidden</textPath></text>",
            "<defs><text id='unused'><textPath>Unused</textPath><tref href='#lost'/></text></defs>",
            "<switch><rect width='5' height='5'/><text><tref href='#lost'/></text></switch>",
            "<defs><g id='empty'/></defs><text><tref href='#empty'/></text>",
        ]
    )
    func hiddenUnselectedOrEmptyTextDoesNotReportMissingContent(_ body: String) throws {
        let issues = try diagnostics(for: body)
        #expect(issues.isEmpty)
    }

    @Test(
        arguments: [
            "<text><tref href='#lost'/></text>",
            "<text>Keep<tspan><tref href='other.svg#lost'/></tspan></text>",
            "<text><textPath path='M0 10H50'><tref href='#lost'/></textPath></text>",
            "<text><tspan visibility='hidden'><tref visibility='visible' href='#lost'/></tspan></text>",
            "<defs><text id='label'><tref href='#lost'/></text></defs><use href='#label'/>",
        ]
    )
    func missingReferenceIsReportedOnceWhenSelected(_ body: String) throws {
        let issues = try diagnostics(for: body)
        #expect(issues == [.missingContent("Unresolved or external SVG text reference")])
    }

    @Test(
        arguments: [
            "<textPath>Missing</textPath>",
            "One <textPath>Missing</textPath> two",
            "<textPath visibility='hidden'><tspan visibility='visible'>Missing</tspan></textPath>",
        ]
    )
    func absentPathGeometryReportsOnlyVisibleCharacters(_ content: String) throws {
        let issues = try diagnostics(for: "<text>\(content)</text>")
        #expect(issues == [.missingContent("Missing SVG text path geometry")])
    }

    @Test
    func missingPathTargetStillReportsContentLoss() throws {
        let issues = try diagnostics(for: "<text><textPath href='#lost'>Missing</textPath></text>")
        #expect(issues == [.missingContent("Unresolved SVG text path")])
    }

    @Test
    func emptyReferencesDoNotSplitOrDisplaceTheFittedLabel() throws {
        let xml = """
            <svg width="80" height="20">
              <text textLength="40">One <textPath path="M0 10H50"><tref href="#lost"/></textPath> two</text>
            </svg>
            """
        let svg = try DOM.SVG.parse(data: Data(xml.utf8))
        let text = try #require(svg.childElements.first as? DOM.Text)
        #expect(text.sections.count == 1)
        #expect(text.value == "One two")
        #expect(text.textLength == 40)
    }

    @Test(
        arguments: [
            "<text><tref href='#lost'/></text>",
            "<text display='none'><tref href='#lost'/></text>",
            "<text><textPath href='#lost'>Label</textPath></text>",
        ]
    )
    func exhaustedReferenceBudgetStillFailsTheLoad(_ body: String) {
        var limits = SVGResourceLimits()
        limits.maxReferences = 0
        #expect(throws: SVGResourceLimitError(resource: .references, limit: 0)) {
            try diagnostics(for: body, limits: limits)
        }
    }

    #if canImport(CoreGraphics)
    @Test
    func hiddenBrokenLabelsLeaveTheVisibleDrawingAvailable() throws {
        let counts = SVG.DiagnosticCounts()
        let xml = """
            <svg width="16" height="16">
              <rect width="16" height="16" fill="red"/>
              <text display="none"><textPath>Unused</textPath><tref href="#lost"/></text>
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted, diagnostics: counts.record)
        #expect(counts[.missingContent] == 0)
        let context = try CGContextTilingTests.makeContext(width: 16, height: 16)
        try context.draw(svg, limits: .untrusted)
        let data = try #require(context.data)
        let bytes = UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * context.height)
        let center = 8 * context.bytesPerRow + 8 * 4
        #expect(Array(bytes[center..<(center + 4)]) == [255, 0, 0, 255])
    }
    #endif
}
