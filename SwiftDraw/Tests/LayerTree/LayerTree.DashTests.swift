//
//  LayerTree.DashTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 13/12/18.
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

import SwiftDrawDOM
@testable import SwiftDraw
import Foundation
import Testing

struct LayerTreeDashTests {

    private func commandStream(_ body: String) throws -> [RendererCommand<LayerTreeProvider.Types>] {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100">\(body)</svg>
                """
        )
        let layer = LayerTree.Builder(svg: svg).makeLayer()
        let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        return generator.renderCommands(for: layer, colorConverter: .default)
    }

    private func dashes(_ svgBody: String, attributes: String = "") throws -> [(phase: Float, lengths: [Float])] {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" \(attributes)>\(svgBody)</svg>
                """
        )
        let layer = LayerTree.Builder(svg: svg).makeLayer()
        let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        return generator.renderCommands(for: layer, colorConverter: .default).compactMap {
            if case let .setLineDash(phase: p, lengths: l) = $0, !l.isEmpty { return (p, l) }
            return nil
        }
    }

    @Test
    func basicDashAndOffset() throws {
        let d = try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="4 2" stroke-dashoffset="1"/>"#)
        #expect(d.count == 1)
        #expect(d[0].lengths == [4, 2])
        #expect(d[0].phase == 1)
    }

    // SwiftDraw fork change. Only the geometry declaring pathLength calibrates its dash lengths.
    @Test(
        arguments: [
            (#"<path d="M0 0H80"/>"#, 80),
            (#"<path d="M0 0H40 M70 10H90"/>"#, 60),
            (#"<line x2="30" y2="40"/>"#, 50),
            (#"<rect width="30" height="10"/>"#, 80),
            (#"<polyline points="0,0 0,30 40,30"/>"#, 70),
            (#"<polygon points="0,0 0,30 40,30"/>"#, 120),
            (#"<circle r="10"/>"#, 20 * Float.pi),
            (#"<ellipse rx="10" ry="10"/>"#, 20 * Float.pi),
            (#"<ellipse rx="8" ry="4"/>"#, 38.754),
            (#"<path d="M0 0C0 40 40 40 40 0"/>"#, 80),
        ] as [(String, Float)]
    )
    func scalesAbsoluteDashLengths(_ shape: String, _ length: Float) throws {
        let geometry = shape.replacingOccurrences(of: "/>", with: #" pathLength="10"/>"#)
        let d = try dashes(
            """
            <g fill="none" stroke="green" stroke-dasharray="3 2" stroke-dashoffset="-1" transform="scale(2)">
              \(geometry)
            </g>
            """
        )
        let dash = try #require(d.first)
        #expect(dash.lengths.count == 2)
        #expect(dash.lengths[0].isApproximately(0.3 * length, tolerance: 0.01))
        #expect(dash.lengths[1].isApproximately(0.2 * length, tolerance: 0.01))
        #expect(dash.phase.isApproximately(-0.1 * length, tolerance: 0.01))
    }

    // SwiftDraw fork change. Core Graphics steps through the phase one dash at a time, so a phase
    // beyond the precision of Double kept it in an endless loop.
    @Test(
        arguments: [
            ("7", 7),
            ("-7", -7),
            ("1000001", 5),
            ("-1000001", -5),
            ("9223372036854775807", 2),
            ("-9223372036854775807", -2),
        ] as [(String, Float)]
    )
    func longPhaseIsReducedToOnePeriod(offset: String, phase: Float) throws {
        let d = try dashes(
            #"<line x2="80" stroke="red" stroke-dasharray="4 2" stroke-dashoffset="\#(offset)"/>"#
        )
        #expect(d.map(\.phase) == [phase])
    }

    @Test
    func calibratedGeometryKeepsPercentagesAndInheritedEmUnits() throws {
        let d = try dashes(
            """
            <g stroke="black" stroke-dasharray="1em 10% 2" font-size="8" stroke-dashoffset="5%" pathLength="12">
              <line x2="40" pathLength="20" font-size="20"/>
              <line x2="40"/>
            </g>
            """
        )
        #expect(d.map(\.lengths) == [[16, 10, 4, 16, 10, 4], [8, 10, 2, 8, 10, 2]])
        #expect(d.map(\.phase) == [5, 5])
    }

    @Test
    func referencedShapeKeepsItsOwnPathLength() throws {
        let d = try dashes(
            """
            <defs><line id="bar" x2="40" pathLength="10"/></defs>
            <use href="#bar" stroke="black" stroke-dasharray="2 1"/>
            """
        )
        #expect(d.first?.lengths == [8, 4])
    }

    @Test(arguments: ["-1", "2px", "5%", "1e999", "NaN", "2 3"])
    func invalidPathLengthKeepsTheUnscaledDash(_ value: String) throws {
        let d = try dashes(
            #"<line x2="80" pathLength="\#(value)" stroke="red" stroke-dasharray="3 2"/>"#
        )
        #expect(d.first?.lengths == [3, 2])
    }

    @Test
    func zeroPathLengthPreservesZeroDashesAndSaturatesPositiveLengths() throws {
        let d = try dashes(
            #"<line x2="80" pathLength="0" stroke="red" stroke-dasharray="0 2" stroke-linecap="round"/>"#
        )
        let dash = try #require(d.first)
        #expect(dash.phase == 0)
        #expect(dash.lengths[0] == 0)
        #expect(dash.lengths[1].isFinite)
        #expect(dash.lengths[1] > 80)
    }

    @Test(
        arguments: [
            (#"stroke-dasharray="0.000001 0.000001""#),
            (#"stroke-dasharray="1 1" pathLength="1e20""#),
            (#"stroke-dasharray="1e-30 1e-30" pathLength="1e30""#),
        ]
    )
    func excessiveDashRepetitionFailsBeforeNativeDrawing(_ attributes: String) throws {
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 200
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 200)) {
            _ = try SVGExecution.run(limits: limits) {
                try commandStream(#"<line x2="80" stroke="red" \#(attributes)/>"#)
            }
        }
    }

    @Test
    func unrepresentableDashCountCannotFitEvenAnUnlimitedIntegerBudget() {
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = .max
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: .max)) {
            _ = try SVGExecution.run(limits: limits) {
                try commandStream(#"<line x2="1e28" stroke="red" stroke-dasharray="1 1"/>"#)
            }
        }
    }

    // SwiftDraw fork change. Measuring the squared distance in Float can turn the
    // same line into either zero length or infinite length at different scales.
    @Test(arguments: [-90, 90])
    func scaledLinesChargeTheSameNumberOfDashComponents(_ exponent: Int) throws {
        let width = Float(sign: .plus, exponent: exponent, significand: 1)
        let dash = width / 1024
        let line = """
            <line x2="\(width)" transform="scale(\(16 / width))" stroke="red" stroke-dasharray="\(dash) \(dash)"/>
            """
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 1024
        let pattern = try SVGExecution.run(limits: limits) { try dashes(line) }
        #expect(pattern.first?.lengths == [dash, dash])
        limits.maxPathSegments -= 1
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 1023)) {
            _ = try SVGExecution.run(limits: limits) { try commandStream(line) }
        }
    }

    @Test(
        arguments: [
            #"line x2="1e-25""#,
            #"path d="M0 0C0 1e-25 1e-25 1e-25 1e-25 0""#,
            #"polyline points="0,0 1e-25,0 0,0""#,
        ]
    )
    func tinyUserSpaceGeometryStillHasFiniteDashWork(_ geometry: String) {
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 200
        let svg = #"<\#(geometry) transform="scale(1e26)" stroke="red" stroke-dasharray="1e-31 1e-31"/>"#
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 200)) {
            _ = try SVGExecution.run(limits: limits) { try commandStream(svg) }
        }
    }

    @Test
    func calibrationAllowsAPathWiderThanFloatWhenEachDashFits() throws {
        let end = Float(sign: .plus, exponent: 127, significand: 1)
        let line = """
            <line x1="-\(end)" x2="\(end)" pathLength="4" stroke="red" stroke-dasharray="1 1"/>
            """
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 4
        let pattern = try SVGExecution.run(limits: limits) { try dashes(line) }
        #expect(pattern.first?.lengths == [end / 2, end / 2])
        limits.maxPathSegments = 3
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 3)) {
            _ = try SVGExecution.run(limits: limits) { try commandStream(line) }
        }
    }

    @Test(
        arguments: [
            (#"rect x="1e10" y="1e10" width="10" height="4""#, 28),
            (#"rect x="1e10" y="1e10" width="20" height="16" rx="6""#, 24 + 12 * Float.pi),
            (#"circle cx="1e10" cy="1e10" r="4""#, 8 * Float.pi),
            (#"ellipse cx="1e10" cy="1e10" rx="8" ry="4""#, 38.754),
        ] as [(String, Float)]
    )
    func boxOriginDoesNotEraseStrokeExtent(geometry: String, perimeter: Float) throws {
        let svg = #"<\#(geometry) stroke="green" stroke-dasharray="1 1" pathLength="1"/>"#
        let dash = try #require(dashes(svg).first?.lengths.first)
        #expect(dash.isApproximately(perimeter, tolerance: 0.001))
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 200
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 200)) {
            _ = try SVGExecution.run(limits: limits) {
                try commandStream(#"<\#(geometry) stroke="red" stroke-dasharray=".001 .001"/>"#)
            }
        }
    }

    @Test
    func oddListRepeats() throws {
        let d = try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="5,3,2"/>"#)
        #expect(d[0].lengths == [5, 3, 2, 5, 3, 2])
    }

    // SwiftDraw fork change. A preceding solid rectangle may already be cached.
    @Test(arguments: ["green", "url(#gradient)", "url(#tile)"])
    func roundedDashesStartAtTheTopTangentForEveryPaint(_ paint: String) throws {
        let geometry = #"x="12" y="8" width="112" height="36" rx="16" ry="8""#
        let commands = try commandStream(
            """
            <defs>
              <linearGradient id="gradient">
                <stop offset="0" stop-color="red"/><stop offset="1" stop-color="blue"/>
              </linearGradient>
              <pattern id="tile" patternUnits="userSpaceOnUse" width="4" height="4">
                <rect width="4" height="4"/>
              </pattern>
            </defs>
            <rect \(geometry) fill="yellow"/>
            <rect \(geometry) fill="none" stroke="\(paint)" stroke-dasharray="8 3"/>
            """
        )
        let contours = commands.compactMap { command -> LayerTree.Path? in
            switch command {
            case .stroke(let shapes), .clipStrokeOutline(let shapes):
                guard case .path(let path) = shapes.first else { return nil }
                return path
            default:
                return nil
            }
        }
        #expect(contours.count == 1)
        let path = try #require(contours.first)
        #expect(path.segments.prefix(2) == [.move(to: .init(28, 8)), .line(to: .init(108, 8))])
        #expect(path.segments.last == .close)
    }

    /// A negative value, garbage or a non-finite value invalidates the attribute without dropping the document.
    @Test(arguments: ["4 -2", "abc", "nan% 5", "inf 5"])
    func invalidDasharrayIsIgnored(_ dasharray: String) throws {
        #expect(try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="\#(dasharray)"/>"#).isEmpty)
    }

    @Test
    func allZeroIsSolid() throws {
        #expect(try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="0 0"/>"#).isEmpty)
    }

    @Test
    func noneOverridesInherited() throws {
        let d = try dashes(
            #"<g stroke-dasharray="4 2"><path d="M0 0 L5 5" stroke="black" stroke-dasharray="none"/><path d="M0 0 L9 9" stroke="black"/></g>"#
        )
        #expect(d.count == 1)
        #expect(d[0].lengths == [4, 2])
    }

    @Test
    func styleAttributeAndGroupInheritance() throws {
        let d = try dashes(
            #"<g style="stroke-dasharray: 6 3; stroke-dashoffset: 2"><path d="M0 0 L50 50" stroke="black"/></g>"#
        )
        #expect(d[0].lengths == [6, 3])
        #expect(d[0].phase == 2)
    }

    @Test
    func percentageRelativeToViewportDiagonal() throws {
        // width=height=100 => normalized diagonal = 100
        let d = try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="10% 5%"/>"#)
        #expect(d[0].lengths[0].isApproximately(10, tolerance: 0.001))
        #expect(d[0].lengths[1].isApproximately(5, tolerance: 0.001))
    }

    @Test
    func solidStrokeEmitsNoDashCommand() throws {
        #expect(try dashes(#"<path d="M0 0 L50 50" stroke="black"/>"#).isEmpty)
    }

    @Test
    func dashIsBracketedByPushAndPop() throws {
        let commands = try commandStream(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="4 2"/>"#)
        let names = commands.map { String(describing: $0).prefix(while: { $0 != "(" }) }
        let dash = try #require(names.firstIndex(of: "setLineDash"))
        let stroke = try #require(names.firstIndex(of: "stroke"))
        #expect(names[dash - 5] == "pushState")  // push, cap, join, width, miter, dash
        #expect(stroke > dash)
        // explicit reset after the stroke, then pop
        guard case let .setLineDash(phase: phase, lengths: lengths) = commands[stroke + 1] else {
            Issue.record("expected dash reset after stroke")
            return
        }
        #expect(phase == 0)
        #expect(lengths == [])
        #expect(names[stroke + 2] == "popState")
    }

    @Test
    func percentageNonSquareViewport() throws {
        let d = try dashes(
            #"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="10% 10%"/>"#,
            attributes: #"viewBox="0 0 200 100""#
        )
        // viewBox 200x100: sqrt((200² + 100²) / 2) = 158.11
        #expect(d[0].lengths[0].isApproximately(15.811, tolerance: 0.01))
    }

    @Test
    func percentageUsesViewBoxNotWidthHeight() throws {
        let d = try dashes(
            #"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="10% 10%"/>"#,
            attributes: #"viewBox="0 0 50 50""#
        )
        #expect(d[0].lengths[0].isApproximately(5, tolerance: 0.001))
    }

    @Test
    func negativeOffsetIsKept() throws {
        let d = try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="4 2" stroke-dashoffset="-3"/>"#)
        #expect(d[0].phase == -3)
    }

    @Test
    func invalidChildDasharrayInheritsFromDashedGroup() throws {
        let d = try dashes(
            #"<g stroke-dasharray="4 2"><path d="M0 0 L50 50" stroke="black" stroke-dasharray="4 -2"/></g>"#
        )
        #expect(d.count == 1)
        #expect(d[0].lengths == [4, 2])
    }

    @Test
    func styleNoneOverridesGroup() throws {
        let d = try dashes(
            #"<g stroke-dasharray="4 2"><path d="M0 0 L50 50" stroke="black" style="stroke-dasharray:none"/></g>"#
        )
        #expect(d.isEmpty)
    }

    @Test
    func nonFiniteOffsetIsZero() throws {
        let d = try dashes(#"<path d="M0 0 L50 50" stroke="black" stroke-dasharray="4 2" stroke-dashoffset="nan%"/>"#)
        #expect(d[0].phase == 0)
    }
}
