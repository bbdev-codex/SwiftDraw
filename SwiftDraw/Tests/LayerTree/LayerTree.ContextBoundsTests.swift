// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeContextBoundsTests {
    private func instance(_ body: String, attributes: String = "") throws -> (LayerTree.Builder, DOM.Use) {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="200" height="200">
                  <defs>\(body)</defs>
                  <use id="instance" href="#target" \(attributes)/>
                </svg>
                """
        )
        let use = try #require(svg.firstGraphicsElement(with: "instance") as? DOM.Use)
        return (LayerTree.Builder(svg: svg), use)
    }

    private func bounds(_ body: String, attributes: String = "") throws -> LayerTree.Rect? {
        let (builder, use) = try instance(body, attributes: attributes)
        return builder.makeContextBounds(for: use, state: builder.createState(for: use, inheriting: .init()))
    }

    @Test
    func rotatedGroupUsesItsChildExtremaInTheCallersCoordinates() throws {
        // A pentagon and its inset scale have the same extrema as the two stars
        // in the objectBoundingBox context pattern. No corner of the group's
        // local rectangle is a vertex of the rotated pentagon.
        let result = try bounds(
            """
            <g id="target" transform="rotate(-45)">
              <rect x="50" y="50" width="100" height="100"/>
              <polygon points="20,75 100,15 180,75 150,175 50,175" transform-origin="100 100" transform="rotate(90)"/>
              <path d="M20 75 L100 15 180 75 150 175 50 175 Z" transform-origin="center" transform="scale(.8)"/>
            </g>
            """,
            attributes: #"transform="rotate(45)""#
        )
        let box = try #require(result)
        let unit = Float(2).squareRoot()
        #expect(box.x.isApproximately(75 / unit, tolerance: 0.001))
        #expect(box.y.isApproximately(-105 / unit, tolerance: 0.001))
        #expect(box.width.isApproximately(230 / unit, tolerance: 0.001))
        #expect(box.height.isApproximately(230 / unit, tolerance: 0.001))
    }

    @Test(arguments: ["symbol", "svg"])
    func innerUseKeepsItsPlacementAndViewportWhileTheOuterUseProvidesTheSpace(_ name: String) throws {
        let value = try bounds(
            """
            <\(name) id="icon" viewBox="0 0 10 10" width="10" height="10" preserveAspectRatio="none">
              <rect x="1" y="2" width="3" height="4"/>
            </\(name)>
            <g id="target" transform="translate(10 20)">
              <use href="#icon" x="5" y="6" width="20" height="30" transform="scale(2)"/>
            </g>
            """,
            attributes: #"x="50" y="70" transform="scale(3)""#
        )
        #expect(value == LayerTree.Rect(x: 24, y: 44, width: 12, height: 24))
    }

    @Test
    func aSymbolKeepsItsOwnPositionAndClipBoundsKeepTheUseTranslation() throws {
        let (builder, use) = try instance(
            """
            <symbol id="target" x="3" y="5" viewBox="0 0 10 10">
              <rect x="1" y="2" width="3" height="4"/>
            </symbol>
            """,
            attributes: #"x="70" y="50" width="20" height="20""#
        )
        let state = builder.createState(for: use, inheriting: .init())
        #expect(builder.makeContextBounds(for: use, state: state) == LayerTree.Rect(x: 5, y: 9, width: 6, height: 8))
        #expect(builder.makeBoundingBox(for: use, state: state) == LayerTree.Rect(x: 75, y: 59, width: 6, height: 8))
    }

    @Test
    func aClipIncludesTheOuterUseTranslationAndTheActualTransformedExtrema() throws {
        let (builder, use) = try instance(
            """
            <g id="target">
              <g transform="matrix(1 0 1 1 0 0)">
                <path d="M0 0 C0 20 20 20 20 0"/>
              </g>
            </g>
            """,
            attributes: #"x="30" y="50""#
        )
        let state = builder.createState(for: use, inheriting: .init())
        let box = try #require(builder.makeBoundingBox(for: use, state: state))
        #expect(box.x.isApproximately(30, tolerance: 0.001))
        #expect(box.y.isApproximately(50, tolerance: 0.001))
        #expect(box.width.isApproximately(40 / Float(2).squareRoot(), tolerance: 0.001))
        #expect(box.height.isApproximately(15, tolerance: 0.001))
    }

    @Test(arguments: [
        "M6 3a24 12 30 1 1 42 7v-8zH-19",
        "M2 2q10 30 20 0t30 0zv-10",
        "M4 3c0 14 10 17 10 6s10 -9 10 0zL-18 14m7 5l6 -2",
    ])
    func streamedClipExtremaMatchTheProjectedPathAfterClosingASubpath(_ data: String) throws {
        let (builder, use) = try instance(
            """
            <g id="target" transform="rotate(37)">
              <path d="\(data)" transform="skewX(15)"/>
            </g>
            """
        )
        let state = builder.createState(for: use, inheriting: .init())
        let painted = try #require(builder.makeContextBounds(for: use, state: state))
        let clip = try #require(builder.makeBoundingBox(for: use, state: state))
        #expect(clip.x.isApproximately(painted.x, tolerance: 0.001))
        #expect(clip.y.isApproximately(painted.y, tolerance: 0.001))
        #expect(clip.width.isApproximately(painted.width, tolerance: 0.001))
        #expect(clip.height.isApproximately(painted.height, tolerance: 0.001))
    }

    @Test
    func incompleteGeometryCanApproximatePaintButCannotClipItsSiblings() throws {
        let (builder, use) = try instance(
            """
            <g id="target">
              <rect width="100" height="40" fill="context-fill"/>
              <image x="80" y="30" href="data:image/png;base64,AQ=="/>
            </g>
            """
        )
        let state = builder.createState(for: use, inheriting: .init())
        let result = builder.makeContextBounds(for: use, state: state)
        #expect(result == LayerTree.Rect(x: 0, y: 0, width: 100, height: 40))
        #expect(builder.makeBoundingBox(for: use, state: state) == nil)
    }

    @Test
    func aShearedCurveUsesTheTransformedDerivative() throws {
        // x(t) = 60t − 40t³ has its maximum at t = 1/√2.
        let value = try bounds(#"<path id="target" d="M0 0 C0 20 20 20 20 0" transform="matrix(1 0 1 1 0 0)"/>"#)
        let box = try #require(value)
        #expect(box.width.isApproximately(40 / Float(2).squareRoot(), tolerance: 0.001))
        #expect(box.height.isApproximately(15, tolerance: 0.001))
    }

    @Test
    func ellipseUsesProjectedRadii() throws {
        let value = try bounds(#"<ellipse id="target" rx="30" ry="20" transform="matrix(1 1 2 -1 10 20)"/>"#)
        let box = try #require(value)
        #expect(box.x.isApproximately(-40, tolerance: 0.001))
        #expect(box.width.isApproximately(100, tolerance: 0.001))
        #expect(box.height.isApproximately(20 * Float(13).squareRoot(), tolerance: 0.001))
    }

    @Test
    func onlyActiveGeometryContributesIncludingHiddenAndUnpaintedShapes() throws {
        let result = try bounds(
            """
            <g id="target">
              <rect width="4" height="4" fill="none"/>
              <circle cx="10" cy="5" r="3" visibility="hidden"/>
              <rect width="120" height="120" style="display:none"/>
              <image x="150" width="-8" height="20" transform="rotate(45)" href="#unused"/>
              <foreignObject x="140" width="0" height="40"/>
              <switch>
                <rect width="150" height="150" requiredExtensions="urn:unknown"/>
                <rect width="17" height="2"/>
                <rect width="90" height="90"/>
              </switch>
            </g>
            """
        )
        #expect(result == LayerTree.Rect(x: 0, y: 0, width: 17, height: 8))
    }

    @Test
    func roundedRectangleUsesProjectedCorners() throws {
        let result = try bounds(
            """
            <rect id="target" x="-50" y="-40" width="100" height="80" rx="30" ry="20"
                  transform="matrix(1 1 2 -1 10 20)"/>
            """
        )
        let box = try #require(result)
        #expect(box.x.isApproximately(-100, tolerance: 0.001))
        #expect(box.width.isApproximately(220, tolerance: 0.001))
        #expect(box.height.isApproximately(80 + 20 * Float(13).squareRoot(), tolerance: 0.001))
    }

    #if canImport(CoreText)
    @Test
    func rotatedTextUsesEachCellsExtrema() throws {
        let single = try bounds(#"<text id="target" transform="rotate(45)" x="20" y="20">A</text>"#)
        let pair = try bounds(
            #"<text id="target" transform="rotate(45)" x="20" y="20">A<tspan x="120" y="120">A</tspan></text>"#
        )
        let first = try #require(single)
        let box = try #require(pair)
        // The two origins lie on the same vertical line after rotation.
        #expect(box.x.isApproximately(first.x, tolerance: 0.001))
        #expect(box.width.isApproximately(first.width, tolerance: 0.001))
        #expect(box.height.isApproximately(first.height + 100 * Float(2).squareRoot(), tolerance: 0.001))
    }

    @Test
    func shearedTextUsesEachBaselineInOneRun() throws {
        let sameLine = try bounds(#"<text id="target" transform="matrix(1 0 -1 1 0 0)">HH</text>"#)
        let stepped = try bounds(
            #"<text id="target" transform="matrix(1 0 -1 1 0 0)" dx="0 100" dy="0 100">HH</text>"#
        )
        let row = try #require(sameLine)
        let box = try #require(stepped)
        // For x' = x − y, the second H moves vertically by 100 with no horizontal displacement.
        #expect(box.x.isApproximately(row.x, tolerance: 0.001))
        #expect(box.width.isApproximately(row.width, tolerance: 0.001))
        #expect(box.height.isApproximately(row.height + 100, tolerance: 0.001))
    }

    @Test
    func pathLabelPreservesTheBoundsOfItsBackground() throws {
        let (builder, use) = try instance(
            """
            <path id="guide" d="M10 20h60"/>
            <g id="target">
              <rect width="100" height="40" fill="context-fill"/>
              <text font-size="8"><textPath href="#guide">x</textPath></text>
            </g>
            """
        )
        var limits = SVG.Limits.untrusted
        limits.maxReferences = 0
        let state = builder.createState(for: use, inheriting: .init())
        let result = try SVGExecution.run(limits: limits) {
            builder.makeContextBounds(for: use, state: state)
        }
        #expect(result == LayerTree.Rect(x: 0, y: 0, width: 100, height: 40))
        // With cascaded font metrics the path cells fit inside the background.
        // Without a state, a strict box must still report unknown text.
        #expect(builder.makeBoundingBox(for: use, state: state) == LayerTree.Rect(x: 0, y: 0, width: 100, height: 40))
        #expect(builder.makeBoundingBox(for: use) == nil)
    }

    @Test
    func shiftedAndFittedCellsTurnWithThePathBeforeProjection() throws {
        let path = try bounds(
            """
            <text id="target" dy="3" text-anchor="middle" transform="rotate(-90)">
              <textPath path="M10 20v100" startOffset="50%" textLength="32" lengthAdjust="spacingAndGlyphs">HH</textPath>
            </text>
            """
        )
        let straight = try bounds(
            #"<text id="target" x="54" y="-7" textLength="32" lengthAdjust="spacingAndGlyphs">HH</text>"#
        )
        let box = try #require(path)
        let expected = try #require(straight)
        #expect(box.x.isApproximately(54, tolerance: 0.001))
        #expect(box.width.isApproximately(32, tolerance: 0.001))
        #expect(box.y.isApproximately(expected.y, tolerance: 0.001))
        #expect(box.height.isApproximately(expected.height, tolerance: 0.001))
    }

    @Test(arguments: [#"path="M10 20h20v20""#, #"path="M30 40V20H10" side="right""#])
    func pathCellsFollowEachTurn(_ guide: String) throws {
        let straight = try bounds(
            """
            <g id="target">
              <text x="10" y="20" textLength="20" lengthAdjust="spacingAndGlyphs">H</text>
              <text x="20" y="-30" transform="rotate(90)" textLength="20" lengthAdjust="spacingAndGlyphs">H</text>
            </g>
            """
        )
        let expected = try #require(straight)
        let path = try bounds(
            """
            <text id="target"><textPath \(guide) textLength="40" lengthAdjust="spacingAndGlyphs">HH</textPath></text>
            """
        )
        let box = try #require(path)
        #expect(box.x.isApproximately(expected.x, tolerance: 0.001))
        #expect(box.y.isApproximately(expected.y, tolerance: 0.001))
        #expect(box.width.isApproximately(expected.width, tolerance: 0.001))
        #expect(box.height.isApproximately(expected.height, tolerance: 0.001))
    }

    @Test
    func pathMeasurementHonorsCalibrationAndInlineContinuation() throws {
        let path = try bounds(
            """
            <path id="guide" d="M10 20h100" transform="translate(2 3)" pathLength="50"/>
            <text id="target"><textPath href="#guide" startOffset="5">H</textPath>H</text>
            """
        )
        let straight = try bounds(#"<text id="target" x="22" y="23">H<tspan x="112" y="23">H</tspan></text>"#)
        let box = try #require(path)
        let expected = try #require(straight)
        #expect(box.x.isApproximately(22, tolerance: 0.001))
        #expect(box.y.isApproximately(expected.y, tolerance: 0.001))
        #expect(box.width.isApproximately(expected.width, tolerance: 0.001))
        #expect(box.height.isApproximately(expected.height, tolerance: 0.001))
    }

    @Test
    func missingAndOffPathCellsDoNotExpandTheBoxOrDuplicateDiagnostics() throws {
        let (builder, use) = try instance(
            """
            <text id="target"><textPath href="#target">X</textPath><textPath path="M10 20h90">H</textPath><textPath
                path="M100 180h10" startOffset="40">W</textPath></text>
            """
        )
        let state = builder.createState(for: use, inheriting: .init())
        let path = LogSink.$diagnostics.withValue({ _ in Issue.record("Measurement emitted a diagnostic") }) {
            builder.makeContextBounds(for: use, state: state)
        }
        let straight = try bounds(#"<text id="target" x="10" y="20">H</text>"#)
        let box = try #require(path)
        let expected = try #require(straight)
        #expect(box.x.isApproximately(expected.x, tolerance: 0.001))
        #expect(box.y.isApproximately(expected.y, tolerance: 0.001))
        #expect(box.width.isApproximately(expected.width, tolerance: 0.001))
        #expect(box.height.isApproximately(expected.height, tolerance: 0.001))
    }
    #endif

    @Test
    func transformingPathSegmentsSpendsWork() throws {
        let steps = String(repeating: " l1 1", count: 100)
        let (builder, use) = try instance(#"<path id="target" transform="rotate(45)" d="M0 0\#(steps)"/>"#)
        let state = builder.createState(for: use, inheriting: .init())
        var limits = SVG.Limits.untrusted
        limits.maxWork = 450
        // Parsing and measuring the local path fit. Re-projecting all 101 segments
        // must consume additional work even when no new path array is allocated.
        let local = try SVGExecution.run(limits: limits) {
            builder.makeBoundingBox(for: use, state: state)
        }
        #expect(local != nil)
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            try SVGExecution.run(limits: limits) {
                _ = builder.makeContextBounds(for: use, state: state)
            }
        }
    }

    @Test
    func unsupportedSwitchLabelLeavesTheFallbacksBounds() throws {
        let box = try bounds(
            """
            <switch id="target">
              <foreignObject width="200" height="180">
                <video xmlns="http://www.w3.org/1999/xhtml">unsupported</video>
              </foreignObject>
              <rect x="7" y="3" width="24" height="12"/>
            </switch>
            """
        )
        #expect(box == LayerTree.Rect(x: 7, y: 3, width: 24, height: 12))
    }

    @Test(arguments: [29, 30])
    func measuringThroughTheLastSupportedLevelPreservesIndependentSiblings(_ nesting: Int) throws {
        // The use, target and leaf take three measurement frames. The next level
        // makes the clip unknowable, but should keep both siblings for paint.
        let deep =
            String(repeating: "<g>", count: nesting) + "<rect x='80' width='10' height='5'/>"
            + String(repeating: "</g>", count: nesting)
        let (builder, use) = try instance(
            """
            <rect id="tile" width="5" height="4"/>
            <g id="target">
              <use href="#tile" x="10"/>
              \(deep)
              <use href="#tile" x="30"/>
            </g>
            """,
            attributes: "x='2'"
        )
        let state = builder.createState(for: use, inheriting: .init())
        let clip = builder.makeBoundingBox(for: use, state: state)
        let paint = builder.makeContextBounds(for: use, state: state)
        if nesting == 29 {
            #expect(clip == LayerTree.Rect(x: 12, y: 0, width: 80, height: 5))
            #expect(paint == LayerTree.Rect(x: 10, y: 0, width: 80, height: 5))
        } else {
            #expect(clip == nil)
            #expect(paint == LayerTree.Rect(x: 10, y: 0, width: 25, height: 4))
        }
    }

    @Test
    func aCycleAndAnOverdeepReferenceHaveNoKnownBounds() throws {
        let cycle = try bounds(##"<use id="target" href="#target"/>"##)
        #expect(cycle == nil)
        let deep =
            "<g id=\"target\">" + String(repeating: "<g>", count: 36)
            + "<circle r=\"8\"/>" + String(repeating: "</g>", count: 37)
        let result = try bounds(deep)
        #expect(result == nil)
    }
}
