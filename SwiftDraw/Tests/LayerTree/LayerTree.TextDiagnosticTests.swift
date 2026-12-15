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
            "<text display='none'><tref visibility='visible' href='#lost'/></text>",
            "<text visibility='hidden' opacity='0'><tref visibility='visible' href='#lost'/></text>",
            "<text visibility='hidden'><tspan display='none'><tref visibility='visible' href='#lost'/></tspan></text>",
            "<text><tspan opacity='0'><tref visibility='visible' href='#lost'/></tspan></text>",
            "<g opacity='0'><text><tref href='#lost'/></text></g>",
            "<g style='opacity:0'><g><text opacity='1'><tref visibility='visible' href='#lost'/></text></g></g>",
            "<g opacity='0'><text><textPath>Unused</textPath></text></g>",
            "<g opacity='0'><text><textPath href='#lost'>Unused</textPath></text></g>",
            "<g opacity='0'><text><textPath path='M0 10H80'><tref href='#lost'/></textPath></text></g>",
            "<g opacity='0'><text dy='2e38 2e38'>AB</text></g>",
            "<defs><text id='unused'><tref href='#lost'/></text></defs><use href='#unused' opacity='0'/>",
            "<text visibility='hidden'><textPath><tref href='#lost'/></textPath></text>",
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
            "<text visibility='hidden'><tref visibility='visible' href='#lost'/></text>",
            "<g visibility='hidden'><text><tspan><tref style='visibility:visible' href='#lost'/></tspan></text></g>",
            "<text visibility='collapse'><textPath visibility='visible'><tref href='#lost'/></textPath></text>",
            "<defs><text id='label'><tref href='#lost'/></text></defs><use href='#label'/>",
            "<g opacity='.001'><text><tref href='#lost'/></text></g>",
            "<defs><g opacity='0'><text id='label'><tref href='#lost'/></text></g></defs><use href='#label'/>",
            """
            <defs><text id="label"><tref href="#lost"/></text></defs>
            <use href="#label" opacity="0"/>
            <use href="#label"/>
            """,
            """
            <clipPath id="letters"><text opacity="0"><tref opacity="0" href="#lost"/></text></clipPath>
            <rect width="10" height="10" clip-path="url(#letters)"/>
            """,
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

    @Test(arguments: ["g", "switch"], ["0", ".001"])
    func unsupportedLabelsReportOnlyAtVisiblePlacements(parent: String, opacity: String) throws {
        let issues = try diagnostics(
            for: """
                <\(parent) opacity="\(opacity)">
                <foreignObject width="80" height="16">
                  <video xmlns="http://www.w3.org/1999/xhtml">Unavailable</video>
                </foreignObject>
                </\(parent)>
                """
        )
        #expect(issues.count == (opacity == "0" ? 0 : 1))
        #expect(issues.allSatisfy { if case .missingContent = $0 { true } else { false } })
    }

    @Test(arguments: ["0", ".001"])
    func switchedLabelsUseTheirOwnOpacity(_ opacity: String) throws {
        let issues = try diagnostics(
            for: """
                <switch>
                  <foreignObject width="80" height="16" opacity="\(opacity)">
                    <video xmlns="http://www.w3.org/1999/xhtml">Unavailable</video>
                  </foreignObject>
                </switch>
                """
        )
        #expect(issues.count == (opacity == "0" ? 0 : 1))
        #expect(issues.allSatisfy { if case .missingContent = $0 { true } else { false } })
    }

    @Test
    func anInvisibleSwitchAlternativeDoesNotHideAnEarlierMissingLabel() throws {
        let issues = try diagnostics(
            for: """
                <switch>
                  <foreignObject width="80" height="16">
                    <video xmlns="http://www.w3.org/1999/xhtml"/>
                  </foreignObject>
                  <foreignObject opacity="0" width="80" height="16">
                    <video xmlns="http://www.w3.org/1999/xhtml"/>
                  </foreignObject>
                </switch>
                """
        )
        #expect(issues.count == 1)
        guard case .missingContent? = issues.first else {
            Issue.record("The active alternative must report its missing label")
            return
        }
    }

    @Test
    func aVisibleChildOfAnOmittedPathStillNeedsGeometry() throws {
        let label = "<text visibility='hidden'><textPath><tspan visibility='visible'>B</tspan></textPath></text>"
        let issues = try diagnostics(for: label)
        #expect(issues == [.missingContent("Missing SVG text path geometry")])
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
            "<g opacity='0'><text><tref href='#lost'/></text></g>",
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
    private func paintedPixels(_ body: String) throws -> [Int] {
        let xml = """
            <svg width="96" height="40" font-family="Helvetica" font-size="26" fill="blue">
              <style>.on { visibility: visible; fill: red }</style>
              \(body)
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        let context = try CGContextTilingTests.makeContext(width: 96, height: 40)
        try context.draw(svg, limits: .untrusted)
        let data = try #require(context.data)
        let bytes = UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * context.height)
        var pixels = [Int]()
        for index in stride(from: 0, to: bytes.count, by: 4) where bytes[index + 3] > 32 {
            pixels.append(index / 4)
            if bytes[index] <= bytes[index + 2] {
                Issue.record("An invisible blue run was painted")
                break
            }
        }
        return pixels
    }

    @Test(
        arguments: [
            "<text y='30' visibility='hidden'>A<tspan visibility='visible' fill='red'>B</tspan>C</text>",
            "<g visibility='collapse'><text y='30'>A<tspan><a class='on'>B</a></tspan>C</text></g>",
            "<text visibility='hidden'><textPath path='M0 30H96'>A<tspan class='on'>B</tspan>C</textPath></text>",
            "<text visibility='hidden'><textPath path='M0 30H96' startOffset='18' class='on'>B</textPath></text>",
            """
            <clipPath id="c" visibility="hidden">
              <text y="30" font-family="Helvetica" font-size="26">A<tspan class="on">B</tspan>C</text>
            </clipPath>
            <rect width="96" height="40" fill="red" clip-path="url(#c)"/>
            """,
        ]
    )
    func aChildCanRestoreVisibilityWhileHiddenGlyphsKeepTheirAdvance(_ body: String) throws {
        let pixels = try paintedPixels(body)
        #expect(pixels.count > 40)
        #expect(pixels.allSatisfy { (15...41).contains($0 % 96) })
    }

    @Test(
        arguments: [
            "<text y='30' display='none'>A<tspan class='on'>B</tspan></text>",
            "<text y='30' visibility='hidden'>A<tspan>B</tspan></text>",
            "<text y='30' visibility='hidden' opacity='0'>A<tspan class='on'>B</tspan></text>",
            "<text y='30' visibility='hidden'><tspan display='none'><tspan class='on'>B</tspan></tspan></text>",
            "<text y='30'><tspan opacity='0'><tspan class='on'>B</tspan></tspan></text>",
            """
            <filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="96" height="40">
              <feFlood flood-color="red"/>
            </filter>
            <text visibility="hidden" filter="url(#f)" y="30">A<tspan>B</tspan></text>
            """,
        ]
    )
    func visibilityCannotRestoreSuppressedText(_ body: String) throws {
        #expect(try paintedPixels(body).isEmpty)
    }

    @Test
    func transparentTextStillSizesAnEnclosingFilter() throws {
        let pixels = try paintedPixels(
            """
            <filter id="paint" x="0" y="0" width="1" height="1">
              <feFlood flood-color="red"/>
            </filter>
            <g filter="url(#paint)"><g opacity="0"><text y="30">BB</text></g></g>
            """
        )
        #expect(pixels.count > 400)
        #expect(pixels.allSatisfy { $0 % 96 < 42 })
    }

    @Test
    func hiddenBrokenLabelsLeaveTheVisibleDrawingAvailable() throws {
        let counts = SVG.DiagnosticCounts()
        let xml = """
            <svg width="16" height="16">
              <rect width="16" height="16" fill="red"/>
              <text display="none"><textPath>Unused</textPath><tref href="#lost"/></text>
              <g opacity="0">
                <text><textPath href="#gone">Unused</textPath><tref href="#lost"/></text>
                <foreignObject width="16" height="16"><video xmlns="http://www.w3.org/1999/xhtml"/></foreignObject>
              </g>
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
