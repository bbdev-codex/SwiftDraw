// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct SVGTextPathBoundsTests {
    enum Effect: CaseIterable {
        case clip, mask, curved, mixed, twoPaths

        var text: String {
            switch self {
            case .clip:
                return """
                    <text clip-path="url(#left)" text-anchor="middle" fill="red"><textPath href="#line" startOffset="50%">HHHH</textPath></text>
                    """
            case .mask:
                return """
                    <text mask="url(#right)" text-anchor="middle" fill="blue"><textPath href="#line" startOffset="50%">HHHH</textPath></text>
                    """
            case .curved:
                return """
                    <text fill="url(#halves)" text-anchor="middle"><textPath href="#bend" startOffset="50%">HH<tspan fill-opacity=".8">HH</tspan></textPath></text>
                    """
            case .mixed:
                return """
                    <text x="12" y="60" fill="url(#halves)">HH<textPath href="#end">HH</textPath></text>
                    """
            case .twoPaths:
                return """
                    <text fill="url(#halves)"><textPath href="#line">HH</textPath><textPath href="#end">HH</textPath></text>
                    """
            }
        }
    }

    @Test(arguments: Effect.allCases, [false, true])
    func usesTheFullLabelInBothDrawingAndPDF(_ effect: Effect, pdf: Bool) throws {
        let xml = """
            <svg width="200" height="94" font-size="40" font-family="monospace">
              <defs>
                <path id="line" d="M12 60H188"/>
                <path id="end" d="M140 60H200"/>
                <path id="bend" d="M12 82Q100 6 188 82"/>
                <clipPath id="left" clipPathUnits="objectBoundingBox"><rect width=".5" height="1"/></clipPath>
                <mask id="right" maskContentUnits="objectBoundingBox"><rect x=".5" width=".5" height="1" fill="white"/></mask>
                <linearGradient id="halves">
                  <stop offset=".5" stop-color="red"/><stop offset=".5" stop-color="blue"/>
                </linearGradient>
              </defs>
              \(effect.text)
            </svg>
            """
        let svg = try SVG(parsingXML: xml, limits: .untrusted)
        let context = try CGContextTilingTests.makeContext(width: 200, height: 94)
        if pdf {
            let bytes = try svg.pdfData(size: svg.size, limits: .untrusted)
            let provider = try #require(CGDataProvider(data: bytes as CFData))
            let page = try #require(CGPDFDocument(provider)?.page(at: 1))
            context.drawPDFPage(page)
        } else {
            try context.draw(svg, limits: .untrusted)
        }

        // A clip keeps red on the left, a mask keeps blue on the right. A paint server
        // should do both, even when the text is drawn as multiple outlines.
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        defer { withExtendedLifetime(context) {} }
        var red = 0, blue = 0, wrong = 0
        for y in 0..<context.height {
            for x in 0..<context.width {
                let p = pixels + context.bytesPerRow * y + 4 * x
                guard p[3] > 127 else { continue }
                if x < 100, p[0] > 127, p[2] < 10 {
                    red += 1
                } else if x >= 100, p[2] > 127, p[0] < 10 {
                    blue += 1
                } else {
                    wrong += 1
                }
            }
        }
        #expect(wrong == 0)
        if effect == .mask {
            #expect(red == 0)
        } else {
            #expect(red > 160)
        }
        if effect == .clip {
            #expect(blue == 0)
        } else {
            #expect(blue > 160)
        }
    }

    @Test
    func anchoringUsesTheSameConditionalSpaceForObjectBoundsAndPaint() throws {
        func painted(_ separator: String, pdf: Bool) throws -> Data {
            let xml = """
                <svg width="220" height="100" font-family="Courier" font-size="48">
                  <defs>
                    <linearGradient id="paint">
                      <stop stop-color="red"/><stop offset="1" stop-color="blue"/>
                    </linearGradient>
                  </defs>
                  <text fill="url(#paint)" text-anchor="middle"><tspan
                    x="95" y="35" font-size="24">HH</tspan>\(separator)<textPath
                    path="M115 85H210" startOffset="50%" font-size="20">HH</textPath></text>
                </svg>
                """
            let svg = try SVG(parsingXML: xml, limits: .untrusted)
            let context = try CGContextTilingTests.makeContext(width: 220, height: 100)
            if pdf {
                let data = try svg.pdfData(size: svg.size, limits: .untrusted)
                let provider = try #require(CGDataProvider(data: data as CFData))
                let page = try #require(CGPDFDocument(provider)?.page(at: 1))
                context.drawPDFPage(page)
            } else {
                try context.draw(svg, limits: .untrusted)
            }
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            defer { withExtendedLifetime(context) {} }
            let pixels = Data(bytes: bytes, count: context.bytesPerRow * context.height)
            let ink = stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 127 }
            #expect(ink.filter { ($0 / 4) % context.width < 115 }.count > 60)
            #expect(ink.filter { ($0 / 4) % context.width >= 115 }.count > 60)
            return pixels
        }
        for pdf in [false, true] {
            let expected = try painted("<tspan xml:space='preserve'> </tspan>", pdf: pdf)
            let collapsed = try painted("\n  ", pdf: pdf)
            let none = try painted("", pdf: pdf)
            #expect(collapsed == expected)
            #expect(collapsed != none)
        }
    }

    @Test
    func plainStrokeAndDecorationDoNotSubdivideTheSameCurveTwice() throws {
        // A fine curve costs 1,023 subdivisions. There is room for one placement and its
        // glyph outlines, but no second measurement pass for these solid paints.
        let xml = """
            <svg width="1100" height="900" font-size="24">
              <text stroke="black" text-decoration="underline"><textPath
                path="M0 40C0 1040 1000 1040 1000 40">H</textPath>H</text>
            </svg>
            """
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 1500
        let svg = try SVG(parsingXML: xml, limits: limits)
        #expect(!svg.commands.isEmpty)
        limits.maxPathSegments = 1000
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 1000)) {
            _ = try SVG(parsingXML: xml, limits: limits)
        }
    }

    @Test
    func rotatedAncestorMeasuresPlacedCellsBeforeUnion() throws {
        func box(_ guide: String, angle: Int) throws -> LayerTree.Rect {
            let svg = try DOM.SVG.parse(
                xml: """
                    <svg width="240" height="180" font-size="28">
                      <g><g transform="rotate(\(angle))">
                        <text><textPath path="\(guide)" textLength="120" lengthAdjust="spacingAndGlyphs">HHHH</textPath></text>
                      </g></g>
                    </svg>
                    """
            )
            let group = try #require(svg.childElements.first)
            let builder = LayerTree.Builder(svg: svg)
            let state = builder.createState(for: group, inheriting: .init())
            return try #require(builder.makeBoundingBox(for: group, state: state))
        }

        let horizontal = try box("M0 0H200", angle: 0)
        let turned = try box("M0 0L160 160", angle: -45)
        #expect(turned.width.isApproximately(120, tolerance: 0.001))
        #expect(turned.height.isApproximately(horizontal.height, tolerance: 0.001))
        #expect(turned.x.isApproximately(horizontal.x, tolerance: 0.001))
        #expect(turned.y.isApproximately(horizontal.y, tolerance: 0.001))
    }

    @Test
    func exhaustedMeasurementCannotClipTheLastSectionAway() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="200" height="100" font-size="28">
                  <defs><path id="guide" d="M140 40H200"/></defs>
                  <text x="12" y="60">H<textPath href="#guide">H</textPath></text>
                </svg>
                """
        )
        let text = try #require(svg.childElements.first as? DOM.Text)
        let builder = LayerTree.Builder(svg: svg)
        let state = builder.createState(for: text, inheriting: .init())
        let full = try #require(builder.makeBoundingBox(for: text, state: state))
        #expect(full.x + full.width > 140)

        // The last allowed visit reaches the text. It cannot reach the guide.
        let budget = builder.measurement
        let lastStep = LayerTree.Builder.MeasurementBudget.maxSteps - 1
        for _ in budget.steps..<lastStep where !budget.spend() {
            Issue.record("Measurement ended before reaching the configured ceiling")
            return
        }
        #expect(builder.makeBoundingBox(for: text, state: state) == nil)
        #expect(budget.steps == lastStep + 1)
    }

    @Test
    func aFilterUsesThePlacedCellsIncludingHiddenTrailingText() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="200" height="100" font-size="28">
                  <filter id="blur"><feGaussianBlur stdDeviation="2"/></filter>
                  <text filter="url(#blur)"><textPath path="M10 60H190" textLength="120"
                    lengthAdjust="spacingAndGlyphs">HH<tspan visibility="hidden">HH</tspan></textPath></text>
                </svg>
                """
        )
        let builder = LayerTree.Builder(svg: svg)
        let text = try #require(svg.childElements.first as? DOM.Text)
        let layer = LayerTree.Layer()
        let state = builder.createState(for: text, inheriting: .init())
        #expect(builder.makeTextContents(from: text, with: state, filteredLayer: layer) != nil)
        let box = try #require(layer.textBounds)
        #expect(box.x.isApproximately(10, tolerance: 0.001))
        #expect(box.width.isApproximately(120, tolerance: 0.001))
        #expect(box.y < 60)
        #expect(box.y + box.height > 60)
        #expect(box == builder.makeBoundingBox(for: text, state: state))
    }
}
#endif
