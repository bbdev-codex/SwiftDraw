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
            "<g opacity='.001'><use href='#missing'/></g>",
            "<defs><g opacity='0'><use id='shared' href='#missing'/></g></defs><use href='#shared'/>",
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

    @Test(arguments: [
        "<symbol id='s'><use href='#gone'/></symbol><use href='#s' width='0'/>",
        "<symbol id='s' height='0'><use href='#gone'/></symbol><use href='#s'/>",
        "<svg width='0' height='16'><use href='#gone'/></svg>",
        "<defs><svg id='s'><use href='#gone'/></svg></defs><use href='#s' height='0'/>",
        "<switch><svg height='0'><use href='#gone'/></svg><use href='#gone'/></switch>",
    ])
    func emptyViewportsDoNotExpandTheirChildren(_ body: String) throws {
        #expect(try diagnostics(for: "<use href='#shape'/>" + body).isEmpty)
    }

    @Test(arguments: [
        "<symbol id='s' width='0'><use href='#gone'/></symbol><use href='#s' width='12'/>",
        "<defs><svg id='s' height='0'><use href='#gone'/></svg></defs><use href='#s' height='12'/>",
        "<defs><g id='s'><use href='#gone'/></g></defs><use href='#s' width='0'/>",
        "<symbol id='s'><use href='#gone'/></symbol><use href='#s' width='0'/><use href='#s'/>",
    ])
    func onlyTheEffectiveViewportOfEachInstanceMatters(_ body: String) throws {
        #expect(try diagnostics(for: body) == [.missingContent("Unresolved or external SVG use reference")])
    }

    @Test(arguments: [
        "width='0' height='1'",
        "width='1'",
        "width='1' height='1' patternTransform='scale(0)'",
        "width='1' height='1' viewBox='0 0 10 0'",
    ])
    func disabledPatternsDoNotExpandTheirTemplate(_ attributes: String) throws {
        let body = """
            <pattern id="base" \(attributes)><use href="#gone"/></pattern>
            <pattern id="p" href="#base"/>
            <use href="#shape"/>
            <rect width="12" height="8" fill="url(#p)"/>
            """
        #expect(try diagnostics(for: body).isEmpty)
    }

    @Test(arguments: [
        "patternUnits='objectBoundingBox'",
        "patternUnits='userSpaceOnUse' patternContentUnits='objectBoundingBox'",
    ])
    func aPatternThatNeedsBoundsDoesNotExpandOnAFlatLine(_ attributes: String) throws {
        let body = """
            <pattern id="p" width="1" height="1" \(attributes)><use href="#gone"/></pattern>
            <line x2="16" stroke="url(#p)"/>
            """
        #expect(try diagnostics(for: "<use href='#shape'/>" + body).isEmpty)
    }

    @Test(arguments: ["width='0'", "maskUnits='userSpaceOnUse' height='0%'"])
    func emptyMaskRegionsDoNotExpandTheirContents(_ attributes: String) throws {
        let body = """
            <mask id="m" \(attributes)><use href="#gone"/></mask>
            <rect width="12" height="8" mask="url(#m)"/>
            """
        #expect(try diagnostics(for: "<use href='#shape'/>" + body).isEmpty)
    }

    @Test(arguments: [
        """
        <pattern id="p" width="1" height="1"><symbol id="s"><use href="#gone"/></symbol></pattern>
        <rect width="16" height="16" fill="url(#p)"/>
        """,
        """
        <mask id="m"><symbol id="s"><use href="#gone"/></symbol></mask>
        <rect width="16" height="16" mask="url(#m)"/>
        """,
        """
        <marker id="arrow"><symbol id="s"><use href="#gone"/></symbol></marker>
        <line x2="16" stroke="black" marker-end="url(#arrow)"/>
        """,
        "<switch><symbol id='s'><use href='#gone'/></symbol></switch>",
    ])
    func aSymbolInsideAnotherContainerStillNeedsAnInstance(_ body: String) throws {
        #expect(try diagnostics(for: "<use href='#shape'/>" + body).isEmpty)
        #expect(
            try diagnostics(for: body + "<use href='#s'/>") == [
                .missingContent("Unresolved or external SVG use reference")
            ]
        )
    }

    @Test(arguments: [
        """
        <pattern id="base" width="0" height="1"><use href="#gone"/></pattern>
        <pattern id="p" href="#base" width="1"/>
        <rect width="12" height="8" fill="url(#p)"/>
        """,
        """
        <pattern id="p" width="1" height="1" patternUnits="userSpaceOnUse"><use href="#gone"/></pattern>
        <line x2="16" stroke="url(#p)"/>
        """,
        """
        <pattern id="p" width="1" height="1" patternUnits="userSpaceOnUse"
                 patternContentUnits="objectBoundingBox" viewBox="0 0 16 16"><use href="#gone"/></pattern>
        <line x2="16" stroke="url(#p)"/>
        """,
        """
        <mask id="m" width="100%"><use href="#gone"/></mask>
        <rect width="12" height="8" mask="url(#m)"/>
        """,
        """
        <marker id="arrow" markerUnits="userSpaceOnUse"><use href="#gone"/></marker>
        <line x2="16" stroke-width="0" marker-end="url(#arrow)"/>
        """,
        """
        <symbol id="s"><use href="#gone"/></symbol>
        <filter id="f"><feImage href="#s"/></filter>
        <rect width="16" height="16" filter="url(#f)"/>
        """,
    ])
    func activePaintStillReportsMissingDescendants(_ body: String) throws {
        #expect(try diagnostics(for: body) == [.missingContent("Unresolved or external SVG use reference")])
    }

    @Test(arguments: [("markerWidth='0'", "1"), ("markerHeight='0'", "1"), ("", "0")] as [(String, String)])
    func disabledMarkersDoNotExpandTheirChildren(attributes: String, stroke: String) throws {
        let body = """
            <marker id="arrow" \(attributes)><use href="#gone"/></marker>
            <line x2="16" stroke-width="\(stroke)" marker-end="url(#arrow)"/>
            """
        #expect(try diagnostics(for: "<use href='#shape'/>" + body).isEmpty)
    }

    @Test(
        arguments: [
            "<use opacity='0' href='#gone'/>",
            "<image opacity='0' width='16' height='16' href='offline.png'/>",
            "<g opacity='0'><g><use opacity='1' visibility='visible' href='#gone'/></g></g>",
            "<g style='opacity:0'><image opacity='1' width='16' height='16' href='offline.png'/></g>",
            "<g opacity='0'><image width='16' height='16' href='data:image/png;base64,A'/></g>",
            "<g opacity='0'><image width='16' height='16' href='data:image/svg+xml,%3Csvg'/></g>",
        ]
    )
    func transparentReferencesDoNotReportMissingPaint(_ body: String) throws {
        #expect(try diagnostics(for: "<use href='#shape'/>" + body).isEmpty)
    }

    @Test(arguments: [
        ("offline.png", "An image names an external resource."),
        ("data:image/png;base64,A", "Could not decode an embedded image."),
    ])
    func aCachedFailureIsReportedOnceAtTheFirstVisibleUse(href: String, message: String) throws {
        let issues = try diagnostics(
            for: """
                <defs><image id="stamp" width="16" height="16" href="\(href)"/></defs>
                <use opacity="0" href="#stamp"/>
                <use href="#missing"/>
                <use href="#stamp"/>
                <use href="#stamp"/>
                """
        )
        // The unrelated missing target separates the hidden instance from the visible ones.
        #expect(issues == [.missingContent("Unresolved or external SVG use reference"), .missingContent(message)])
    }

    @Test
    func transparentImagesStillRespectTheByteLimit() {
        var limits = SVGResourceLimits()
        limits.maxEmbeddedBytes = 0
        #expect(throws: SVGResourceLimitError(resource: .embeddedBytes, limit: 0)) {
            try diagnostics(
                for: "<image opacity='0' width='16' height='16' href='data:image/png;base64,AAAA'/>",
                limits: limits
            )
        }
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
