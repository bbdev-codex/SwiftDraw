//
//  LayerTree.TextPathTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 3/6/17.
//  Copyright 2020 WhileLoop Pty Ltd. All rights reserved.
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

@testable import SwiftDraw
@testable import SwiftDrawDOM
import Foundation
import Testing

struct LayerTreePathMeasureTests {

    typealias Point = LayerTree.Point

    private func path(_ segments: LayerTree.Path.Segment...) -> LayerTree.Path {
        LayerTree.Path(segments)
    }

    @Test
    func lineLength() {
        let measure = LayerTree.Path.Measure(path(.move(to: Point(0, 0)), .line(to: Point(30, 40))))
        #expect(measure.length == 50)
    }

    // SwiftDraw fork change. Charge generated lines before flattening curves for text.
    @Test
    func curveSubdivisionsShareTheDocumentBudget() throws {
        let curve = path(
            .move(to: Point(0, 0)),
            .cubic(to: Point(1000, 0), control1: Point(0, 1000), control2: Point(1000, 1000))
        )
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 80
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 80)) {
            _ = try SVGExecution.run(limits: limits) { LayerTree.Path.Measure(curve) }
        }
        let measured = try SVGExecution.run(limits: limits) { LayerTree.Path.Measure(curve, purpose: .lengthOnly) }
        #expect(measured.lines.isEmpty)
        #expect(measured.length.isApproximately(2000, tolerance: 0.01))
        #expect(measured.upperBound == 3000)
        #expect(measured.subpaths == 1)
    }

    @Test
    func curveLengthBoundsAvoidFlatteningForOrdinaryDashes() throws {
        let curve = path(
            .move(to: Point(0, 0)),
            .cubic(to: Point(1000, 0), control1: Point(0, 1000), control2: Point(1000, 1000)),
            .close,
            .move(to: Point(800, 0)),
            .line(to: Point(700, 0))
        )
        var limits = SVG.Limits.untrusted
        limits.maxWork = 5
        let measured = try SVGExecution.run(limits: limits) { LayerTree.Path.Measure(curve, purpose: .upperBound) }
        #expect(measured.upperBound == 4100)
        #expect(measured.subpaths == 2)
        #expect(measured.lines.isEmpty)
        #expect(throws: SVG.LimitError(resource: .work, limit: 5)) {
            _ = try SVGExecution.run(limits: limits) { LayerTree.Path.Measure(curve, purpose: .lengthOnly) }
        }
    }

    @Test
    func moveDoesNotAddLength() {
        let measure = LayerTree.Path.Measure(
            path(
                .move(to: Point(0, 0)),
                .line(to: Point(10, 0)),
                .move(to: Point(100, 100)),
                .line(to: Point(100, 20))
            )
        )
        #expect(measure.length == 90)
        #expect(measure.position(at: 10)?.point == Point(10, 0))
        #expect(measure.position(at: 10.5)?.point == Point(100, 99.5))
    }

    @Test
    func closeAddsTheLineBackToTheStart() {
        let measure = LayerTree.Path.Measure(
            path(
                .move(to: Point(0, 0)),
                .line(to: Point(10, 0)),
                .line(to: Point(10, 10)),
                .close
            )
        )
        #expect(abs(measure.length - (20 + Float(200).squareRoot())) < 0.0001)
    }

    @Test
    func circleLength() {
        let circle = LayerTree.Shape.ellipse(within: LayerTree.Rect(x: 0, y: 0, width: 100, height: 100)).path
        let measure = LayerTree.Path.Measure(circle)
        #expect(abs(measure.length - 100 * .pi) < 0.05)
    }

    @Test(
        arguments: [
            (0, Point(0, 0), 0),
            (5, Point(5, 0), 0),
            (10, Point(10, 0), 0),
            (15, Point(10, 5), Float.pi / 2),
            (20, Point(10, 10), Float.pi / 2),
        ] as [(Float, Point, Float)]
    )
    func positionAndAngle(distance: Float, point: Point, angle: Float) throws {
        let measure = LayerTree.Path.Measure(
            path(.move(to: Point(0, 0)), .line(to: Point(10, 0)), .line(to: Point(10, 10)))
        )
        let position = try #require(measure.position(at: distance))
        #expect(position.point == point)
        #expect(abs(position.angle - angle) < 0.0001)
    }

    @Test(arguments: [-0.1, 20.1] as [Float])
    func positionOffTheEndsIsNil(distance: Float) {
        let measure = LayerTree.Path.Measure(
            path(.move(to: Point(0, 0)), .line(to: Point(10, 0)), .line(to: Point(10, 10)))
        )
        #expect(measure.position(at: distance) == nil)
    }

    @Test
    func emptyPathHasNoPositions() {
        let measure = LayerTree.Path.Measure(path(.move(to: Point(5, 5))))
        #expect(measure.length == 0)
        #expect(measure.position(at: 0) == nil)
    }

    @Test
    func curveTangentFollowsTheCurve() throws {
        // a quarter circle-ish curve from heading right to heading down
        let measure = LayerTree.Path.Measure(
            path(
                .move(to: Point(0, 0)),
                .cubic(to: Point(100, 100), control1: Point(55, 0), control2: Point(100, 45))
            )
        )
        let start = try #require(measure.position(at: 0.01))
        let end = try #require(measure.position(at: measure.length))
        #expect(abs(start.angle) < 0.05)
        #expect(abs(end.angle - .pi / 2) < 0.05)
        #expect(end.point == Point(100, 100))
    }
}

struct LayerTreeTextPathTests {

    typealias Builder = LayerTree.Builder
    typealias Point = LayerTree.Point

    @Test(
        arguments: [
            (nil, 0),
            (.length(25), 25),
            (.length(-10), -10),
            (.percentage(50), 100),
            (.percentage(12.5), 25),
        ] as [(DOM.TextPath.Offset?, Float)]
    )
    func startOffset(offset: DOM.TextPath.Offset?, expected: Float) {
        #expect(Builder.makeStartOffset(offset, pathLength: 200) == expected)
    }

    private let line = LayerTree.Path.Measure(LayerTree.Path([.move(to: Point(0, 0)), .line(to: Point(0, 100))]))

    @Test(
        arguments: [
            (.length(10), 40, 50),
            (.length(-10), 40, -50),
            (.percentage(25), 40, 50),
            (.percentage(25), 0, 50),
            (.length(0), 0, 0),
        ] as [(DOM.TextPath.Offset, Float, Float)]
    )
    func calibratesOnlyAbsoluteDistances(_ offset: DOM.TextPath.Offset, _ length: Float, _ expected: Float) {
        let value = Builder.makeStartOffset(offset, pathLength: 200, calibration: length)
        #expect(value.isApproximately(expected, tolerance: 0.001))
    }

    @Test(arguments: [-20, 20] as [Float])
    func nonzeroOffsetsOnZeroLengthCalibrationFallOffThePath(_ offset: Float) {
        let distance = Builder.makeStartOffset(.length(offset), pathLength: 200, calibration: 0)
        #expect(distance.isInfinite)
        #expect(distance.sign == offset.sign)
        #expect(Builder.makeGlyphTransform(midpoint: distance, advance: 10, along: line) == nil)
    }

    @Test
    func bidiDisplacementKeepsLogicalOffsetsOnVisualGlyphs() throws {
        let run = Builder.ShapedRun(
            fontName: "Example",
            glyphs: [
                .init(glyph: 2, x: 0, advance: 8, index: 1),
                .init(glyph: 1, x: 8, advance: 5, index: 0),
            ]
        )
        let characters = Builder.makeShapedCharacters([run], for: Array("אב"), visualOrder: true)
        try #require(characters.count == 2)
        #expect(characters[0].glyphs.first?.glyph == 1)
        #expect(characters[0].visualOffset.isApproximately(8, tolerance: 0.001))
        #expect(characters[1].visualOffset.isApproximately(-5, tolerance: 0.001))
    }

    private func loop(path: LayerTree.Path? = nil, offset: Float) -> Builder.TextPathLayout {
        let rectangle =
            path
            ?? LayerTree.Path([
                .move(to: Point(0, 0)), .line(to: Point(30, 0)),
                .line(to: Point(30, 20)), .line(to: Point(0, 20)), .close,
            ])
        return Builder.TextPathLayout(path: rectangle, measure: .init(rectangle), offset: offset)
    }

    @Test(
        arguments: [
            (.start, 0, 10, 0), (.start, 0, 100, 90), (.start, 0, 101, nil),
            (.start, 0, -1, nil), (.middle, -75, 25, 40), (.middle, -75, 125, 40),
            (.middle, -75, 24, nil), (.middle, -75, 126, nil),
            (.end, -120, 20, 90), (.end, -120, 19, nil), (.end, -120, 121, nil),
        ] as [(DOM.TextAnchor, Float, Float, Float?)]
    )
    func closedSubpathsPermitOneTurnAboutThePhysicalAnchor(
        _ anchor: DOM.TextAnchor,
        _ shift: Float,
        _ midpoint: Float,
        _ expected: Float?
    ) throws {
        let layout = loop(offset: 90)
        let distance = layout.distance(midpoint: midpoint, shift: shift, anchor: anchor)
        if let expected {
            let value = try #require(distance)
            #expect(value.isApproximately(expected, tolerance: 0.001))
        } else {
            #expect(distance == nil)
        }
    }

    @Test(arguments: [-225, -25, 75, 375] as [Float])
    func closedPathOffsetsMoveTheEndpointInBothDirections(_ offset: Float) throws {
        let layout = loop(offset: offset)
        #expect(layout.endpoint(side: .left).isApproximately(75, tolerance: 0.001))
        #expect(layout.endpoint(side: .right).isApproximately(25, tolerance: 0.001))
        let mid = try #require(layout.distance(midpoint: 30, shift: 0, anchor: .start))
        #expect(mid.isApproximately(5, tolerance: 0.001))
    }

    @Test
    func closedPathReducesLargeOffsetsBeforeAddingGlyphAdvances() throws {
        let layout = loop(offset: 1_000_000_000)
        let mid = try #require(layout.distance(midpoint: 3, shift: 0, anchor: .start))
        #expect(mid.isApproximately(3, tolerance: 0.001))
    }

    @Test
    func openAndMultipleSubpathsDoNotWrap() throws {
        let open = loop(
            path: LayerTree.Path([.move(to: Point(0, 0)), .line(to: Point(50, 0)), .line(to: Point(0, 0))]),
            offset: 90
        )
        #expect(!open.wraps)
        #expect(open.endpoint(side: .left).isApproximately(100, tolerance: 0.001))
        let multiple = loop(
            path: LayerTree.Path([
                .move(to: Point(0, 0)), .line(to: Point(25, 0)), .close,
                .move(to: Point(0, 0)), .line(to: Point(25, 0)), .close,
            ]),
            offset: 90
        )
        #expect(!multiple.wraps)
        #expect(multiple.endpoint(side: .right).isApproximately(0, tolerance: 0.001))
        // After a close, a new line without a move starts its own subpath.
        let implicit = loop(
            path: LayerTree.Path([
                .move(to: Point(0, 0)), .line(to: Point(25, 0)), .close,
                .line(to: Point(0, 25)), .close,
            ]),
            offset: 90
        )
        #expect(!implicit.wraps)
        #expect(!loop(path: LayerTree.Path([.move(to: .zero), .close]), offset: 0).wraps)
        #expect(!loop(offset: .infinity).wraps)
    }

    @Test
    func glyphIsCentredOnItsMidpointAndTurnedToThePath() throws {
        // the path heads down (+y): the glyph's x-axis turns to +y and its baseline origin moves back half its advance
        let m = try #require(Builder.makeGlyphTransform(midpoint: 40, advance: 10, along: line))
        #expect(approx(m.transform(point: Point(0, 0)), Point(0, 35)))
        #expect(approx(m.transform(point: Point(10, 0)), Point(0, 45)))
        // above the baseline (-y) is on the left of the direction of travel
        #expect(approx(m.transform(point: Point(5, -10)), Point(10, 40)))
    }

    @Test
    func rightSideTracesThePathFromItsEnd() throws {
        let m = try #require(Builder.makeGlyphTransform(midpoint: 40, advance: 10, along: line, side: .right))
        #expect(approx(m.transform(point: Point(0, 0)), Point(0, 65)))
        #expect(approx(m.transform(point: Point(10, 0)), Point(0, 55)))
    }

    @Test(arguments: [-0.5, 100.5] as [Float])
    func glyphOffTheEndOfThePathIsNotPlaced(midpoint: Float) {
        #expect(Builder.makeGlyphTransform(midpoint: midpoint, advance: 10, along: line) == nil)
        #expect(Builder.makeGlyphTransform(midpoint: midpoint, advance: 10, along: line, side: .right) == nil)
    }

    private func geometry(_ body: String) throws -> LayerTree.Path? {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">
                  \(body)
                </svg>
                """
        )
        let text = try #require(svg.childElements.compactMap { $0 as? DOM.Text }.first)
        let textPath = try #require(text.textPath)
        return Builder(svg: svg).makeTextPathGeometry(for: textPath)
    }

    @Test
    func geometryIsTheReferencedPathWithItsTransform() throws {
        let path = try #require(
            try geometry(
                """
                <defs><path id="p" d="M 0 0 L 10 0" transform="translate(5 6)" /></defs>
                <text><textPath href='#p'>a</textPath></text>
                """
            )
        )
        #expect(path.segments == [.move(to: Point(5, 6)), .line(to: Point(15, 6))])
    }

    @Test
    func geometryOfABasicShape() throws {
        let path = try #require(
            try geometry(
                """
                <defs><line id="l" x1="1" y1="2" x2="3" y2="4" /></defs>
                <text><textPath href="#l">a</textPath></text>
                """
            )
        )
        #expect(path.segments == [.move(to: Point(1, 2)), .line(to: Point(3, 4))])
    }

    @Test
    func rectangleStartsAtTheTopLeftAndRunsClockwise() throws {
        let path = try #require(
            try geometry(
                """
                <defs><rect id="r" x="5" y="10" width="80" height="40" /></defs>
                <text><textPath href="#r">label</textPath></text>
                """
            )
        )
        let measured = LayerTree.Path.Measure(path)
        #expect(measured.position(at: 0)?.point == Point(5, 10))
        #expect(measured.position(at: 80)?.point == Point(85, 10))
        #expect(measured.position(at: 120)?.point == Point(85, 50))
    }

    @Test
    func roundedRectangleStartsAfterTheCornerRadius() throws {
        let path = try #require(
            try geometry(
                """
                <defs><rect id="r" x="5" y="10" width="80" height="40" rx="8" ry="4" /></defs>
                <text><textPath href="#r">label</textPath></text>
                """
            )
        )
        let measured = LayerTree.Path.Measure(path)
        #expect(measured.position(at: 0)?.point == Point(13, 10))
        #expect(measured.position(at: 64)?.point == Point(77, 10))
        #expect(measured.position(at: 72)?.point.y ?? 0 > 10)
    }

    @Test(arguments: ["<circle id='c' cx='50' cy='50' r='25'/>", "<ellipse id='c' cx='50' cy='50' rx='25' ry='10'/>"])
    func circularShapesStartAtThreeOClockAndRunClockwise(_ shape: String) throws {
        let path = try #require(
            try geometry(
                """
                <defs>\(shape)</defs>
                <text><textPath href="#c">label</textPath></text>
                """
            )
        )
        let measured = LayerTree.Path.Measure(path)
        #expect(measured.position(at: 0)?.point == Point(75, 50))
        #expect(measured.position(at: 5)?.point.y ?? 0 > 50)
        #expect(Builder.TextPathLayout(path: path, measure: measured, offset: 0).wraps)
    }

    @Test
    func externalPathFragmentsDoNotAliasLocalShapes() throws {
        #expect(
            try geometry(
                """
                <defs><path id="p" d="M 0 0 L 10 0"/></defs>
                <text><textPath href="other.svg#p">a</textPath></text>
                """
            ) == nil
        )
    }

    @Test
    func pathAttributeIsPreferredToHref() throws {
        let path = try #require(
            try geometry(
                """
                <defs><path id="p" d="M 0 0 L 10 0" /></defs>
                <text><textPath href='#p' path="M 0 0 L 0 20">a</textPath></text>
                """
            )
        )
        #expect(path.segments == [.move(to: Point(0, 0)), .line(to: Point(0, 20))])
    }

    @Test
    func missingReferenceHasNoGeometry() throws {
        #expect(try geometry(#"<text><textPath href='#missing'>a</textPath></text>"#) == nil)
    }

    private func layer(_ body: String) throws -> LayerTree.Layer {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="200" height="200">
                  <defs><path id="p" d="M 0 100 L 100 100" /></defs>
                  \(body)
                </svg>
                """
        )
        return Builder(svg: svg).makeLayer()
    }

    private func shapes(in layer: LayerTree.Layer) -> [(LayerTree.Path, LayerTree.FillAttributes)] {
        layer.contents.flatMap { contents -> [(LayerTree.Path, LayerTree.FillAttributes)] in
            switch contents {
            case let .shape(.path(path), _, fill): return [(path, fill)]
            case .layer(let child): return shapes(in: child)
            default: return []
            }
        }
    }

    @Test
    func missingPathDrawsNothing() throws {
        let layer = try layer(#"<text><textPath href='#missing'>abc</textPath></text>"#)
        #expect(shapes(in: layer).isEmpty)
    }

    #if canImport(CoreText)
    @Test
    func closedLabelWrapsFromTheLastEdgeToTheFirst() throws {
        let tree = try layer(
            """
            <text font-family="Helvetica" font-size="12">
                <textPath path="M50 60h80v40h-80z" startOffset="235">IIIIII</textPath>
            </text>
            """
        )
        let box = try #require(shapes(in: tree).first?.0.bounds)
        #expect(box.minX < 46)
        #expect(box.maxX > 60)
    }

    @Test
    func rightToLeftStartAnchorsUseTheClosingEdge() throws {
        let tree = try layer(
            """
            <text direction="rtl" font-size="12">
                <textPath path="M50 60h80v40h-80z">HH</textPath>
            </text>
            """
        )
        let box = try #require(shapes(in: tree).first?.0.bounds)
        #expect(box.minX < 46)
        #expect(box.maxX <= 50)
        #expect(box.minY >= 60)
        #expect(box.maxY > 70)
    }

    @Test
    func multiplePathsHaveIndependentStartingPoints() throws {
        let tree = try layer(
            """
            <text font-size="16">
                <textPath href="#p">HH</textPath>
                <textPath path="M20 145 H180" fill="blue">HH</textPath>
            </text>
            """
        )
        let boxes = shapes(in: tree).map { $0.0.bounds }
        try #require(boxes.count == 2)
        #expect((boxes[1].minX - boxes[0].minX).isApproximately(20, tolerance: 0.001))
        #expect((boxes[1].minY - boxes[0].minY).isApproximately(45, tolerance: 0.001))
    }

    @Test
    func baselineShiftsContinueAcrossPathsWithoutCarryingTheAdvance() throws {
        let tree = try layer(
            """
            <text font-size="16" dy="12">
                <textPath href="#p">H</textPath>
                <textPath href="#p">H</textPath>
            </text>
            """
        )
        let boxes = shapes(in: tree).map { $0.0.bounds }
        try #require(boxes.count == 2)
        #expect(boxes[0].maxY.isApproximately(112, tolerance: 0.001))
        #expect(boxes[1].minY.isApproximately(boxes[0].minY, tolerance: 0.001))
        #expect(boxes[1].minX.isApproximately(boxes[0].minX, tolerance: 0.001))
    }

    private func textPosition(in node: LayerTree.Layer) -> Point? {
        for item in node.contents {
            switch item {
            case .text("After", let position, _): return position
            case .layer(let child):
                if let position = textPosition(in: child) { return position }
            default: break
            }
        }
        return nil
    }

    @Test
    func fullyUndisplayedPathContentDoesNotSetAContinuationPoint() throws {
        let tree = try layer(
            """
            <text x="24" y="32"><textPath href="#p"><tspan display="none">X</tspan></textPath>After</text>
            """
        )
        #expect(textPosition(in: tree) == Point(24, 32))
        #expect(shapes(in: tree).isEmpty)
    }

    @Test
    func discardedPathControlsLeaveTheNextListValueForStraightText() throws {
        let tree = try layer(
            """
            <text x="0 90" y="0 40"><textPath href="#p">&#x2067;A&#x2069;&#x00AD;</textPath>After</text>
            """
        )
        #expect(textPosition(in: tree) == Point(90, 40))
    }

    @Test
    func hiddenChildrenOnAPathLeaveTheNextCoordinatesForStraightText() throws {
        let tree = try layer(
            """
            <style>.skip { display: none }</style>
            <text x="0 90" y="0 40" dx="0 3" dy="0 7"><textPath href="#p">A<tspan
              display="none">B</tspan><tspan class="skip">C</tspan></textPath>After</text>
            """
        )
        #expect(textPosition(in: tree) == Point(93, 47))
    }

    @Test(arguments: [
        "<tspan visibility='hidden'>B</tspan>", "<tspan>&#x0306;</tspan>", "<tspan font-size='0'>B</tspan>",
    ])
    func aSeparateAddressablePathCharacterConsumesItsSlot(_ span: String) throws {
        let tree = try layer(
            """
            <text x="0 24 90" y="0 0 40"><textPath href="#p">и\(span)</textPath>After</text>
            """
        )
        #expect(textPosition(in: tree) == Point(90, 40))
    }

    @Test
    func hiddenInlineTextDoesNotAdvanceThePathPositionOrRotationLists() throws {
        let hidden = try layer(
            """
            <text x="20 45 80" rotate="0 30 60">A<tspan display="none">B</tspan><textPath href="#p">HH</textPath></text>
            """
        )
        let plain = try layer(
            """
            <text x="20 45 80" rotate="0 30 60">A<textPath href="#p">HH</textPath></text>
            """
        )
        let expected = shapes(in: plain).map { $0.0.bounds }
        try #require(expected.count == 2)
        #expect(shapes(in: hidden).map { $0.0.bounds } == expected)
    }

    @Test
    func unpositionedTextAfterAPathStartsAtItsEndpoint() throws {
        let tree = try layer(
            """
            <text font-size="16"><textPath href="#p">First</textPath>After</text>
            """
        )
        #expect(textPosition(in: tree) == Point(100, 100))
        #expect(shapes(in: tree).count == 1)
    }

    @Test(
        arguments: [
            ("left", "125%", Point(60, 20)),
            ("right", "125%", Point(20, 60)),
            ("left", "-25%", Point(20, 60)),
            ("right", "-25%", Point(60, 20)),
        ] as [(String, String, Point)]
    )
    func straightTextFollowsTheAdjustedClosedPathEndpoint(_ side: String, _ offset: String, _ expected: Point) throws {
        let tree = try layer(
            """
            <text font-size="12"><textPath path="M10 20h60v40h-60z"
              side="\(side)" startOffset="\(offset)">H</textPath>After</text>
            """
        )
        let position = try #require(textPosition(in: tree))
        #expect(position.x.isApproximately(expected.x, tolerance: 0.001))
        #expect(position.y.isApproximately(expected.y, tolerance: 0.001))
        #expect(shapes(in: tree).count == 1)
    }

    @Test
    func aSpaceBeforeAPathUsesItsOwnFontAndThePreviousAnchor() throws {
        func left(
            _ suffix: String,
            nested: String = "",
            anchor: String = "middle",
            attributes: String = "",
            pathText: String = "I"
        ) throws -> LayerTree.Float {
            let tree = try layer(
                """
                <style>.skip { display: none }</style>
                <text font-family="Courier" font-size="32" text-anchor="\(anchor)">
                  <tspan x="120" y="40" stroke="black" font-size="16">HH\(nested)</tspan>\(suffix)<textPath
                    href="#p" startOffset="50%" \(attributes)>\(pathText)</textPath>
                </text>
                """
            )
            let box = try #require(shapes(in: tree).first?.0.bounds)
            try #require(box.minY > 10 && box.maxY < 60)
            return box.minX
        }
        let explicit = "<tspan xml:space='preserve'> </tspan>"
        let middle = try left("")
        let offset = try middle - left(explicit)
        try #require(offset > 9 && offset < 10)
        #expect(try (middle - left("   \n   ")).isApproximately(offset, tolerance: 0.001))
        #expect(try (middle - left("\t", nested: " ")).isApproximately(offset / 2, tolerance: 0.001))
        #expect(try (middle - left(explicit + "   ")).isApproximately(offset, tolerance: 0.001))
        #expect(try left(" ", anchor: "start") == left("", anchor: "start"))
        let end = try left("", anchor: "end")
        #expect(try (end - left(" ", anchor: "end")).isApproximately(2 * offset, tolerance: 0.001))
        #expect(try left(" ", attributes: "display='none'") == middle)
        #expect(try left(" ", attributes: "class='skip'") == middle)
        #expect(try left(" ", pathText: "<tspan class='skip'>I</tspan>") == middle)
        let hidden = "<tspan class='skip'>I</tspan>"
        #expect(try left(" ", pathText: hidden + " " + hidden) == middle)
        #expect(try left(" ", pathText: hidden + " <tspan> </tspan>" + hidden) == middle)
        #expect(try left(" ", pathText: "<tspan><tspan display='none'>I</tspan></tspan>") == middle)
        #expect(try left(" ", pathText: "&#x2067;&#x00AD;&#x2069;") == middle)
        #expect(try left(" ", pathText: "&#x2067; &#x2069;") == middle)
        #expect(try left(" &#x200E;", pathText: "&#xAD; &#xAD;") == middle)
        #expect(try left(" &#x200E;", attributes: "display='none'") == middle)
        let shifted = try left(explicit)
        #expect(try left(" &#x200E; ") == shifted)
        #expect(try left(" ", pathText: "&#x2067;" + explicit + "&#x2069;") == shifted)
        #expect(try left(" ", pathText: hidden + " " + explicit) == shifted)
        #expect(try left("<tspan class='skip'> </tspan> ") == shifted)
        #expect(try left(" " + hidden, pathText: hidden) == middle)
        #expect(try left(" " + hidden, attributes: "display='none'") == middle)
        #expect(try left(" " + hidden) == shifted)
        #expect(try left(" " + hidden, pathText: hidden + " I") == shifted)
        #expect(try left(" ", pathText: "<tspan visibility='hidden'>I</tspan>") == shifted)
        #expect(try left(" ", pathText: "<tspan font-size='0'>I</tspan>") == shifted)
        #expect(try left(" ", pathText: "&#x00AD;I") == shifted)
        #expect(try left(" <tspan class='skip'>X</tspan> ") == shifted)
        #expect(try left(explicit + "<tspan display='none'>X</tspan> ") == shifted)
    }

    @Test
    func aCollapsedSeparatorBeforeAPathConsumesOnePosition() throws {
        func make(_ suffix: String) throws -> LayerTree.Layer {
            try layer(
                """
                <text x="5 18 48 86" y="0 0 0 25" dx="0 0 2 4" dy="0 0 0 3" rotate="0 90 25 0">A\(suffix)<textPath
                  href="#p">H</textPath>After</text>
                """
            )
        }
        let collapsed = try make(" \t\n ")
        let explicit = try make("<tspan xml:space='preserve'> </tspan>")
        #expect(textPosition(in: collapsed) == Point(90, 28))
        #expect(textPosition(in: explicit) == Point(90, 28))
        let visible = shapes(in: collapsed).map { $0.0.bounds }
        try #require(!visible.isEmpty)
        #expect(visible == shapes(in: explicit).map { $0.0.bounds })
        #expect(try visible != shapes(in: make("")).map { $0.0.bounds })
    }

    @Test
    func anInlineSeparatorAdvancesFromThePathEndpoint() throws {
        let tree = try layer(
            """
            <text font-family="Courier" font-size="20"><textPath href="#p">A</textPath>   <tspan>After</tspan></text>
            """
        )
        let position = try #require(textPosition(in: tree))
        #expect(position.x > 110 && position.x < 114)
        #expect(position.y.isApproximately(100, tolerance: 0.001))
    }

    @Test
    func relativeOffsetsPersistAndAbsoluteYIsIgnored() throws {
        let tree = try layer(
            """
            <text font-size="14" x="8" y="70"><textPath href="#p">H<tspan x="30" y="42" dx="4" dy="-8">H</tspan><tspan x="60">H</tspan></textPath></text>
            """
        )
        let boxes = shapes(in: tree).map { $0.0.bounds }
        try #require(boxes.count == 3)
        #expect(boxes[0].minX > 8 && boxes[0].minX < 11)
        #expect((boxes[1].minX - boxes[0].minX).isApproximately(26, tolerance: 0.001))
        #expect((boxes[2].minX - boxes[1].minX).isApproximately(26, tolerance: 0.001))
        #expect((boxes[1].minY - boxes[0].minY).isApproximately(-8, tolerance: 0.001))
        #expect(boxes[2].minY.isApproximately(boxes[1].minY, tolerance: 0.001))
    }

    @Test
    func pathSpacingAndWidthFittingChangeAdvances() throws {
        func width(_ attributes: String) throws -> Float {
            let tree = try layer(
                """
                <text font-size="12"><textPath href="#p" \(attributes)>HHH</textPath></text>
                """
            )
            return try #require(shapes(in: tree).first?.0.bounds.width)
        }
        let normal = try width("")
        let spaced = try width("letter-spacing='5'")
        let fitted = try width("textLength='70' lengthAdjust='spacingAndGlyphs'")
        #expect((spaced - normal).isApproximately(10, tolerance: 0.001))
        #expect(fitted > 60 && fitted <= 70)
    }

    @Test
    func rotationTurnsEachGlyphAboutItsBaselineOrigin() throws {
        let flat = try layer(#"<text font-size="16"><textPath href='#p'>I</textPath></text>"#)
        let turned = try layer(#"<text font-size="16" rotate="90"><textPath href='#p'>I</textPath></text>"#)
        let first = try #require(shapes(in: flat).first?.0.bounds)
        let second = try #require(shapes(in: turned).first?.0.bounds)
        #expect(second.width.isApproximately(first.height, tolerance: 0.001))
        #expect(second.height.isApproximately(first.width, tolerance: 0.001))
    }

    @Test
    func undisplayedPathsHaveNoInk() throws {
        let tree = try layer(#"<text><textPath href='#p' display="none">Hidden</textPath></text>"#)
        #expect(shapes(in: tree).isEmpty)
    }

    @Test
    func explicitPathLengthScalesOffsetsAfterTransform() throws {
        let tree = try layer(
            """
            <defs><path id="scaled" d="M 0 40 H 80" pathLength="8" transform="scale(2)"/></defs>
            <text font-size="12"><textPath href="#scaled" startOffset="2">H</textPath></text>
            """
        )
        let bounds = try #require(shapes(in: tree).first?.0.bounds)
        #expect(bounds.minX >= 40 && bounds.minX < 43)
        #expect(bounds.maxY.isApproximately(80, tolerance: 0.001))
    }

    @Test
    func glyphsBecomeOutlinesFilledLikeShapes() throws {
        let layer = try layer(
            #"<text font-size="20" fill="red"><textPath href='#p'>ab<tspan fill="blue">c</tspan></textPath></text>"#
        )
        let shapes = shapes(in: layer)
        #expect(
            shapes.map(\.1.fill) == [
                .color(.rgba(r: 1, g: 0, b: 0, a: 1, space: .srgb)),
                .color(.rgba(r: 0, g: 0, b: 1, a: 1, space: .srgb)),
            ]
        )
        let bounds = try #require(shapes.first?.0.bounds)
        // on the path's baseline, from its start
        #expect(bounds.minX >= 0 && bounds.minX < 5)
        #expect(bounds.maxY > 99 && bounds.maxY < 101)
    }

    @Test
    func spanWithoutDisplayIsNotDrawnAndTakesNoSpace() throws {
        let hidden = try layer(
            #"<text font-size="20"><textPath href='#p'>a<tspan display="none" fill="red">MMM</tspan>b</textPath></text>"#
        )
        let plain = try layer(#"<text font-size="20"><textPath href='#p'>ab</textPath></text>"#)
        let black = LayerTree.FillAttributes.Fill.color(.rgba(r: 0, g: 0, b: 0, a: 1, space: .srgb))
        #expect(shapes(in: hidden).map(\.1.fill) == [black, black])
        // "b" ends where it does without the hidden span
        let end = try #require(shapes(in: hidden).last?.0.bounds.maxX)
        let plainEnd = try #require(shapes(in: plain).last?.0.bounds.maxX)
        #expect(abs(end - plainEnd) < 0.01)
    }

    @Test
    func glyphsOffTheEndOfThePathAreNotDrawn() throws {
        let layer = try layer(#"<text font-size="20"><textPath href='#p'>MMMMMMMMMMMMMMMMMMMM</textPath></text>"#)
        let bounds = try #require(shapes(in: layer).first?.0.bounds)
        // twenty Ms are far longer than the path: only those with their midpoint on it are drawn
        #expect(bounds.maxX <= 100 + 10)
        #expect(bounds.maxX > 80)
    }

    @Test
    func clipPathClipsWithTheGlyphOutlines() throws {
        let layer = try layer(
            """
            <clipPath id="c"><text font-size="20"><textPath href='#p' fill="red">a<tspan fill="blue">b</tspan></textPath></text></clipPath>
            <rect width="200" height="200" clip-path="url(#c)" />
            """
        )
        func masks(in layer: LayerTree.Layer) -> [LayerTree.Layer] {
            (layer.mask.map { [$0] } ?? [])
                + layer.contents.flatMap { contents -> [LayerTree.Layer] in
                    guard case .layer(let child) = contents else { return [] }
                    return masks(in: child)
                }
        }
        let mask = try #require(masks(in: layer).first)
        let fills = shapes(in: mask).map(\.1.fill)
        #expect(fills.count == 2)
        #expect(fills.allSatisfy { $0 == .color(.rgba(r: 1, g: 1, b: 1, a: 1, space: .srgb)) })
    }

    @Test
    func middleAnchorCentresTheTextOnTheOffset() throws {
        let layer = try layer(
            #"<text font-size="10" text-anchor="middle"><textPath href='#p' startOffset="50%">HHHH</textPath></text>"#
        )
        let bounds = try #require(shapes(in: layer).first?.0.bounds)
        #expect(abs(bounds.midX - 50) < 1)
    }
    #endif

    private func approx(_ lhs: Point, _ rhs: Point) -> Bool {
        abs(lhs.x - rhs.x) < 0.0001 && abs(lhs.y - rhs.y) < 0.0001
    }
}
