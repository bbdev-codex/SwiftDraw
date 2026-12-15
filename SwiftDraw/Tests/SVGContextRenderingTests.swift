// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

struct SVGContextRenderingTests {
    private enum Ink: String {
        case red, blue, green, forest, clear

        var rgba: [Int] {
            switch self {
            case .red: return [255, 0, 0, 255]
            case .blue: return [0, 0, 255, 255]
            case .green: return [0, 255, 0, 255]
            case .forest: return [0, 128, 0, 255]
            case .clear: return [0, 0, 0, 0]
            }
        }
    }

    private let stops = """
        <stop stop-color="red"/><stop offset=".5" stop-color="red"/>
        <stop offset=".5" stop-color="blue"/><stop offset="1" stop-color="blue"/>
        """

    /// Check the same labeled locations on direct drawing and a fresh copy of the PDF.
    /// All samples are in solid interiors, away from the hard stops or any outlines.
    private func check(
        _ body: String,
        _ samples: [(Int, Ink)],
        warnings: Int = 0,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let data = Data(
            """
            <svg xmlns="http://www.w3.org/2000/svg" width="120" height="20">\(body)</svg>
            """.utf8
        )
        let counts = SVG.DiagnosticCounts()
        let svg = try SVG(parsing: data, limits: .untrusted, diagnostics: counts.record)
        #expect(counts[.missingContent] == 0, sourceLocation: sourceLocation)
        #expect(counts[.warning] == warnings, sourceLocation: sourceLocation)
        for pdf in [false, true] {
            let ctx = try CGContextTilingTests.makeContext(width: 120, height: 20)
            if pdf {
                let bytes = try svg.pdfData(size: svg.size, limits: .untrusted)
                let provider = try #require(CGDataProvider(data: bytes as CFData))
                let document = try #require(CGPDFDocument(provider))
                let page = try #require(document.page(at: 1))
                ctx.drawPDFPage(page)
            } else {
                try ctx.draw(svg, limits: .untrusted)
            }
            let pixels = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
            for (x, ink) in samples {
                let p = 10 * ctx.bytesPerRow + 4 * x
                let color = (0..<4).map { Int(pixels[p + $0]) }
                let matches = zip(color, ink.rgba).allSatisfy { abs($0 - $1) < 4 }
                #expect(matches, "x=\(x), PDF=\(pdf), expected \(ink), got \(color)", sourceLocation: sourceLocation)
            }
        }
    }

    enum Embedded: CaseIterable {
        case png, svg

        var source: String {
            switch self {
            case .png:
                // A 2 by 2 square of CSS green.
                return "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAACAQMAAABIeJ9nAAAAA1BMVEUAgACc"
                    + "+aWRAAAADElEQVQI12NgYGAAAAAEAAEnNCcKAAAAAElFTkSuQmCC"
            case .svg:
                let xml = """
                    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 4 4">
                      <rect width="4" height="4" fill="green"/>
                    </svg>
                    """
                return "data:image/svg+xml;base64," + Data(xml.utf8).base64EncodedString()
            }
        }
    }

    private func imageRow(_ format: Embedded, imageFirst: Bool) -> String {
        let rect = #"<rect width="80" height="20" fill="context-fill"/>"#
        let image = #"<image x="100" height="20" href="\#(format.source)"/>"#
        return """
            <defs>
              <linearGradient id="g">\(stops)</linearGradient>
              <g id="row">\(imageFirst ? image + rect : rect + image)</g>
            </defs>
            <use href="#row" fill="url(#g)"/>
            """
    }

    @Test(arguments: Embedded.allCases, [false, true])
    func anImplicitImageWidthParticipatesInTheSharedRamp(_ format: Embedded, imageFirst: Bool) throws {
        try check(
            imageRow(format, imageFirst: imageFirst),
            [(5, .red), (51, .red), (71, .blue), (90, .clear), (110, .forest)]
        )
    }

    @Test(arguments: [false, true])
    func measuringAnImageDoesNotPayForItsPixelsOrChildElementsTwice(imageFirst: Bool) throws {
        func load(_ format: Embedded, with limits: SVG.Limits) throws {
            let body = imageRow(format, imageFirst: imageFirst)
            let xml = #"<svg width="120" height="20">\#(body)</svg>"#
            _ = try SVG(parsingXML: xml, limits: limits)
        }
        var limits = SVG.Limits.untrusted
        limits.maxImagePixels = 4
        try load(.png, with: limits)
        limits.maxImagePixels = 3
        #expect(throws: SVG.LimitError(resource: .imagePixels, limit: 3)) {
            try load(.png, with: limits)
        }

        // Eleven outer elements and two in the embedded SVG.
        limits = .untrusted
        limits.maxElements = 13
        try load(.svg, with: limits)
        limits.maxElements = 12
        #expect(throws: SVG.LimitError(resource: .elements, limit: 12)) {
            try load(.svg, with: limits)
        }
    }

    @Test
    func textOnAPathDoesNotEraseItsNeighborsPaint() throws {
        try check(
            """
            <defs>
              <linearGradient id="g">\(stops)</linearGradient>
              <path id="p" d="M10 8h70"/>
              <g id="row">
                <rect width="100" height="20" fill="context-fill"/>
                <text font-size="6"><textPath href="#p">x</textPath></text>
              </g>
            </defs>
            <use href="#row" fill="url(#g)"/>
            """,
            [(5, .red), (40, .red), (70, .blue)]
        )
    }

    @Test
    func complexUnmeasuredGeometryStillDrawsItsLocalRamp() throws {
        let nested = String(repeating: "<g>", count: 36)
        let end = String(repeating: "</g>", count: 36)
        try check(
            """
            <defs>
              <linearGradient id="g">\(stops)</linearGradient>
              <g id="row">\(nested)<rect width="80" height="20" fill="context-fill"/>\(end)</g>
            </defs>
            <use href="#row" x="20" fill="url(#g)"/>
            """,
            [(15, .clear), (30, .red), (54, .red), (64, .blue), (94, .blue)],
            warnings: 1
        )
    }

    @Test
    func theRampSpansTransformedSiblingsAndSurvivesASecondUse() throws {
        try check(
            """
            <defs>
              <linearGradient id="ramp">\(stops)</linearGradient>
              <g id="pair" fill="context-fill">
                <rect width="20" height="20"/>
                <rect transform="translate(40) scale(-1 1)" width="20" height="20"/>
              </g>
              <use id="inner" x="5" href="#pair" fill="context-stroke"/>
            </defs>
            <use x="10" href="#pair" fill="url(#ramp)"/>
            <use x="65" href="#inner" stroke="url(#ramp)"/>
            """,
            [
                (4, .clear), (13, .red), (27, .red), (33, .blue), (46, .blue),
                (62, .clear), (74, .red), (87, .red), (93, .blue), (106, .blue),
            ]
        )
    }

    @Test
    func theUsePositionMovesTheCoordinateSystemButAnInnerTransformDoesNot() throws {
        try check(
            """
            <defs>
              <linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" x2="40">\(stops)</linearGradient>
              <rect id="tile" transform="translate(10)" width="40" height="20" fill="context-stroke"/>
            </defs>
            <use href="#tile" stroke="url(#g)"/>
            <use x="60" href="#tile" stroke="url(#g)"/>
            """,
            [(13, .red), (24, .blue), (46, .blue), (73, .red), (84, .blue), (106, .blue)]
        )
    }

    @Test
    func repeatedMarkerContentsSampleDifferentPartsOfOneGradient() throws {
        try check(
            """
            <defs>
              <linearGradient id="ramp">\(stops)</linearGradient>
              <marker id="point" markerUnits="userSpaceOnUse" refX="8" refY="8"
                      markerWidth="16" markerHeight="16" orient="90">
                <rect width="16" height="16" fill="context-stroke"/>
              </marker>
            </defs>
            <path fill="none" d="M20 10 L40 4 L80 16 L100 10" stroke="url(#ramp)"
                  marker-start="url(#point)" marker-mid="url(#point)" marker-end="url(#point)"/>
            """,
            [(16, .red), (24, .red), (36, .red), (44, .red), (76, .blue), (84, .blue), (96, .blue), (104, .blue)]
        )
    }

    @Test
    func aDegenerateConnectorSelectsTheAuthoredFallbackAtTheMarker() throws {
        try check(
            """
            <defs>
              <linearGradient id="ramp">\(stops)</linearGradient>
              <marker id="point" markerUnits="userSpaceOnUse" refX="6" refY="6" markerWidth="12" markerHeight="12">
                <circle cx="6" cy="6" r="6" fill="context-stroke"/>
              </marker>
            </defs>
            <path d="M4 10H80" stroke="url(#ramp) lime" marker-end="url(#point)"/>
            """,
            [(77, .green), (83, .green)]
        )
    }

    @Test
    func aRadialGradientKeepsItsCenterInTheContextBox() throws {
        try check(
            """
            <defs>
              <radialGradient id="ramp">\(stops)</radialGradient>
              <g id="pair">
                <rect width="20" height="20" fill="context-fill"/>
                <rect transform="translate(20)" width="20" height="20" fill="context-fill"/>
              </g>
            </defs>
            <use href="#pair" fill="url(#ramp)" transform="translate(20) scale(2 1)"/>
            """,
            [(28, .blue), (49, .red), (69, .red), (92, .blue)]
        )
    }

    @Test
    func shiftedAndMirroredTilesKeepTheContextPatternPhase() throws {
        try check(
            """
            <defs>
              <pattern id="stripes" width="16" height="20" patternUnits="userSpaceOnUse">
                <rect width="8" height="20" fill="red"/>
                <rect x="8" width="8" height="20" fill="blue"/>
              </pattern>
              <g id="tiles">
                <rect transform="translate(4)" width="32" height="20" fill="context-stroke"/>
                <rect transform="translate(68) scale(-1 1)" width="32" height="20" fill="context-stroke"/>
              </g>
            </defs>
            <use x="6" href="#tiles" stroke="url(#stripes)"/>
            """,
            [(12, .red), (16, .blue), (32, .blue), (40, .red), (45, .red), (48, .blue), (55, .red), (65, .blue)]
        )
    }

    @Test
    func isolatedAdditiveForegroundKeepsTheUseGradient() throws {
        // Adding a color to opaque black gives the original color. The synthetic
        // filter image must keep the gradient aligned to the whole 80-unit row,
        // even when the foreground is drawn backwards and ends before the row.
        try check(
            """
            <defs>
              <linearGradient id="g">\(stops)</linearGradient>
              <g id="row" style="isolation:isolate">
                <rect width="80" height="20" fill="black"/>
                <rect transform="translate(60) scale(-1 1)" style="mix-blend-mode:plus-lighter"
                      width="60" height="20" fill="context-fill"/>
                <rect x="60" width="20" height="20" fill="context-fill"/>
              </g>
            </defs>
            <use href="#row" x="20" fill="url(#g)"/>
            """,
            [(8, .clear), (28, .red), (55, .red), (65, .blue), (75, .blue), (92, .blue), (112, .clear)]
        )
    }

    @Test
    func everyPlacementOfASharedMarkerBlendsWithTheBackdrop() throws {
        // Away from the thin connector, only the sum of the two dark reds can
        // give full red. A missing or normally composited marker fails here.
        try check(
            """
            <defs>
              <marker id="m" markerUnits="userSpaceOnUse" markerWidth="12" markerHeight="12" refX="6" refY="6">
                <rect width="12" height="12" fill="context-stroke" style="mix-blend-mode:plus-lighter"/>
              </marker>
            </defs>
            <rect width="120" height="20" fill="#7f0000"/>
            <path d="M20 7H60H100" fill="none" stroke="#800000"
                  marker-start="url(#m)" marker-mid="url(#m)" marker-end="url(#m)"/>
            """,
            [(20, .red), (60, .red), (100, .red)]
        )
    }

    @Test
    func clippingTheFirstMarkerDoesNotCropAnIsolatedBlendAtLaterVertices() throws {
        // The left five units of the first marker fall outside the document.
        // Both ends of the second marker must still be visible.
        try check(
            """
            <defs>
              <marker id="m" markerUnits="userSpaceOnUse" markerWidth="12" markerHeight="12" refX="6" refY="6">
                <g style="isolation:isolate">
                  <rect width="12" height="12" fill="#7f0000"/>
                  <rect width="12" height="12" fill="context-stroke" style="mix-blend-mode:plus-lighter"/>
                </g>
              </marker>
            </defs>
            <path d="M1 7H60" fill="none" stroke="#800000" marker-start="url(#m)" marker-end="url(#m)"/>
            """,
            [(2, .red), (9, .clear), (52, .clear), (56, .red), (60, .red), (64, .red), (68, .clear)]
        )
    }

    @Test
    func usePaintSurvivesTheBackdropBlendPass() throws {
        try check(
            """
            <defs>
              <linearGradient id="g">\(stops)</linearGradient>
              <g id="row">
                <rect style="mix-blend-mode:multiply" width="40" height="20" fill="context-fill"/>
                <rect x="40" width="40" height="20" fill="context-fill"/>
              </g>
            </defs>
            <rect width="120" height="20" fill="white"/>
            <use href="#row" x="20" fill="url(#g)"/>
            """,
            [(28, .red), (52, .red), (68, .blue), (92, .blue)]
        )
    }
}
#endif
