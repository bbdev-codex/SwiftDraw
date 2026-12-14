// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

#if !canImport(Darwin)
import Synchronization
#endif

struct LayerTreeUseDiagnosticTests {
    private func diagnostics(for body: String, limits: SVGResourceLimits = .init()) throws -> [SVGDiagnostic] {
        let xml = """
            <svg width="32" height="16" xmlns:xlink="http://www.w3.org/1999/xlink">
              <defs><rect id="shape" width="16" height="16"/></defs>
              \(body)
            </svg>
            """
        let issues = Mutex([SVGDiagnostic]())
        try LogSink.$diagnostics.withValue({ issue in
            issues.withLock { $0.append(issue) }
        }) {
            try SVGResourceBudget.run(configuration: limits) {
                let svg = try DOM.SVG.parse(data: Data(xml.utf8))
                _ = LayerTree.Builder(svg: svg).makeLayer()
            }
        }
        return issues.copy()
    }

    @Test(
        arguments: [
            "<use href='#missing'/>",
            "<use xlink:href='sprite.svg#shape'/>",
            "<use href='https://example.invalid/private.svg#shape'/>",
            "<g visibility='hidden'><use visibility='visible' href='#missing'/></g>",
            "<symbol id='badge'><use href='#missing'/></symbol><use href='#badge'/>",
        ]
    )
    func unresolvedVisibleUseReportsMissingContentWithoutItsAddress(_ body: String) throws {
        let issues = try diagnostics(for: body)
        #expect(issues == [.missingContent("Unresolved or external SVG use reference")])
    }

    @Test(
        arguments: [
            "<use href='#shape'/>",
            "<symbol id='badge'><use href='#shape'/></symbol><use href='#badge'/>",
            "<symbol id='unused'><use href='#missing'/></symbol>",
            "<defs><use id='unused' href='#missing'/></defs>",
            "<g display='none'><use href='#missing'/></g>",
            "<style>use { display: none }</style><use href='#missing'/>",
            "<g visibility='hidden'><use href='#missing'/></g>",
            "<switch><rect width='8' height='8'/><use href='#missing'/></switch>",
            "<use id='cycle' href='#cycle'/>",
        ]
    )
    func localHiddenOrRecursiveUseDoesNotReportMissingContent(_ body: String) throws {
        let issues = try diagnostics(for: body)
        #expect(issues.isEmpty)
    }

    @Test
    func referenceLimitStillFailsTheLoad() {
        var limits = SVGResourceLimits()
        limits.maxReferences = 0
        #expect(throws: SVGResourceLimitError(resource: .references, limit: 0)) {
            try diagnostics(for: "<use href='#shape'/>", limits: limits)
        }
    }

    #if canImport(CoreGraphics)
    @Test
    func missingSpriteReachesThePublicDiagnosticCounter() throws {
        let counts = SVG.DiagnosticCounts()
        let xml = "<svg width='20' height='20'><title>Save</title><use href='icons.svg#save'/></svg>"
        let svg = try SVG(parsingXML: xml, limits: .untrusted, diagnostics: counts.record)
        #expect(svg.title == "Save")
        #expect(counts.counts == [.missingContent: 1])
    }
    #endif
}
