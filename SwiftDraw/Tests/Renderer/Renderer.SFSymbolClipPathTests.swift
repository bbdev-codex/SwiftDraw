//
//  Renderer.SFSymbolClipPathTests.swift
//  SwiftDraw
//
//  Created by SwiftDraw contributors
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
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

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

#if canImport(CoreGraphics)
import CoreGraphics

struct RendererSFSymbolClipPathTests {

    // MARK: - Issue #37 reproduction

    /// The exact SVG from the GitHub issue used as the reproducer for the missing clip-path
    /// support warning. Pre-fix this rendered nothing and emitted "clip-path unsupported".
    /// Post-fix it must produce the baked intersection (the clipping circle).
    @Test func issue37RectClippedByCircleProducesIntersectedPath() throws {
        let svg = try DOM.SVG.parse(
            #"""
            <svg width="100" height="100" viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
              <defs>
                <clipPath id="clip1">
                  <circle cx="50" cy="50" r="30"/>
                </clipPath>
              </defs>
              <rect x="0" y="0" width="100" height="100" fill="red" clip-path="url(#clip1)"/>
            </svg>
            """#
        )

        let template = try SFSymbolTemplate.parse(SFSymbolRenderer.render(svg: svg))

        #expect(!template.regular.contents.paths.isEmpty)
        #expect(!template.ultralight.contents.paths.isEmpty)
        #expect(!template.black.contents.paths.isEmpty)
    }

    // MARK: - Clip shape coverage (asserted on raw symbol paths in user space)

    @Test(
        arguments: [
            // 100x100 rect ∩ rect(20,20,60,60) = rect(20,20,60,60)
            ("clip-rect.svg", .init(x: 20, y: 20, width: 60, height: 60), 0.01),
            // 100x100 rect ∩ circle(50,50,r=30) = circle(50,50,r=30) → bounds(20,20,60,60)
            ("clip-circle.svg", .init(x: 20, y: 20, width: 60, height: 60), 0.5),
            // 100x100 rect ∩ ellipse(cx=50,cy=50,rx=40,ry=20) = ellipse → bounds(10,30,80,40)
            ("clip-ellipse.svg", .init(x: 10, y: 30, width: 80, height: 40), 0.5),
            // Triangle(50,10)-(90,90)-(10,90) → bounds(10,10,80,80)
            ("clip-polygon.svg", .init(x: 10, y: 10, width: 80, height: 80), 0.5),
            ("clip-path-element.svg", .init(x: 20, y: 20, width: 60, height: 60), 0.5),
            // Two overlapping circles centered at (35,50) and (65,50) with r=20, unioned.
            // Union extents: x ∈ [15,85], y ∈ [30,70]
            ("clip-multi-shape.svg", .init(x: 15, y: 30, width: 70, height: 40), 0.5),
            // Outer 80x80 with inner 40x40 hole using evenodd → bounds remain 10,10,80,80
            ("clip-rule-evenodd.svg", .init(x: 10, y: 10, width: 80, height: 80), 0.5),
            // rect(20,20,60,60) clipped by bbox-relative rect (0.25,0.25,0.5,0.5)
            // → user-space rect (35,35,30,30)
            ("clip-units-bbox.svg", .init(x: 35, y: 35, width: 30, height: 30), 0.5),
            // Clip fully contains the shape, so it keeps its original bounds
            ("clip-contains.svg", .init(x: 20, y: 20, width: 60, height: 60), 0.5),
            // Clip child rect(0,0,40,40) with transform translate(30,30) → effective (30,30,40,40)
            ("clip-transform-child.svg", .init(x: 30, y: 30, width: 40, height: 40), 0.5),
            // 100x100 rect drawn with translate(50,50), clipped by circle(0,0,r=30) in local space.
            // Post-transform clip is a circle at (50,50) with r=30 → bounds (20,20,60,60)
            ("clip-transformed-element.svg", .init(x: 20, y: 20, width: 60, height: 60), 0.5),
        ] as [(String, LayerTree.Rect, LayerTree.Float)]
    )
    func clipIntersectionBounds(resource: String, expected: LayerTree.Rect, tolerance: LayerTree.Float) throws {
        let paths = try makeSymbolPaths(forResource: resource)
        try #require(paths.count == 1)
        expectBounds(paths[0].path.bounds, equal: expected, tolerance: tolerance)
    }

    @Test(arguments: ["evenodd", "nonzero"])
    func overlappingSilhouettesUnionIndependently(of rule: String) throws {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return }
        let svg = try DOM.SVG.parse(
            """
            <svg width="100" height="60" xmlns="http://www.w3.org/2000/svg">
              <defs>
                <clipPath id="c" clip-rule="\(rule)">
                  <path d="M10 10h50v40H10z"/>
                  <path d="M90 10H40v40h50z"/>
                </clipPath>
              </defs>
              <rect width="100" height="60" clip-path="url(#c)"/>
            </svg>
            """
        )
        let result = try #require(SFSymbolRenderer.getPaths(for: svg))
        try #require(result.count == 1)
        let path = CGProvider().createPath(from: .path(result[0].path))
        #expect(path.contains(CGPoint(x: 20, y: 25)))
        #expect(path.contains(CGPoint(x: 50, y: 25)))
        #expect(path.contains(CGPoint(x: 70, y: 25)))
        #expect(!path.contains(CGPoint(x: 5, y: 25)))
    }

    @Test func clipOnGroupAppliesToAllChildren() throws {
        let paths = try makeSymbolPaths(forResource: "clip-group.svg")
        // Two rects in a clipped group; each gets independently intersected with the rect clip.
        // Each result fits inside (20,20,60,60).
        #expect(paths.count > 0)
        for sp in paths {
            let b = sp.path.bounds
            #expect(b.minX >= 19.5)
            #expect(b.maxX <= 80.5)
            #expect(b.minY >= 19.5)
            #expect(b.maxY <= 80.5)
        }
    }

    @Test func clipFullyOutsideShapeDropsPath() throws {
        let paths = try makeSymbolPaths(forResource: "clip-outside.svg")
        #expect(paths.isEmpty)
    }

    // SwiftDraw fork change. A deep group must leave its siblings untouched and
    // apply nested clips to the appropriate paths in the original drawing order.
    @Test
    func deepGroupsPreserveOrderSourceIndicesAndClipScope() throws {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return }
        func paths(depth: Int) throws -> [SFSymbolRenderer.SymbolPath] {
            let open = String(repeating: #"<g transform="translate(1 0)">"#, count: depth)
            let close = String(repeating: "</g>", count: depth)
            let xml = """
                <svg width="700" height="60" xmlns="http://www.w3.org/2000/svg">
                  <defs>
                    <clipPath id="window"><rect x="2" width="16" height="25"/></clipPath>
                    <clipPath id="small"><rect x="6" y="8" width="9" height="7"/></clipPath>
                  </defs>
                  <rect x="1" width="3" height="6" class="hierarchical-0"/>
                  <g transform="translate(\(500 - depth) 0)">
                    \(open)
                    <g clip-path="url(#window)">
                      <rect width="24" height="5" class="hierarchical-1"/>
                      <g clip-path="url(#small)">
                        <rect y="10" width="24" height="10" class="hierarchical-2"/>
                        <rect y="18" width="24" height="4"/>
                      </g>
                    </g>
                    \(close)
                  </g>
                  <rect x="600" y="20" width="5" height="5" class="hierarchical-3"/>
                </svg>
                """
            return try SVGExecution.run(limits: .default) {
                let svg = try DOM.SVG.parse(data: Data(xml.utf8))
                return SFSymbolRenderer.getPaths(for: svg) ?? []
            }
        }
        let flat = try paths(depth: 0)
        let deep = try paths(depth: 498)
        try #require(flat.count == 4)
        try #require(deep.count == 4)
        #expect(deep.map(\.class) == ["hierarchical-0", "hierarchical-1", "hierarchical-2", "hierarchical-3"])
        #expect(deep[0].source == flat[0].source)
        #expect(deep[3].source == flat[3].source)
        for i in [1, 2] {
            #expect(deep[i].source.count == flat[i].source.count + 498)
            var expected = flat[i].source
            let common = zip(expected, deep[i].source).prefix { $0 == $1 }.count
            expected.insert(contentsOf: repeatElement(0, count: 498), at: common)
            #expect(deep[i].source == expected)
        }
        let boxes: [LayerTree.Rect] = [
            .init(x: 1, y: 0, width: 3, height: 6),
            .init(x: 502, y: 0, width: 16, height: 5),
            .init(x: 506, y: 10, width: 9, height: 5),
            .init(x: 600, y: 20, width: 5, height: 5),
        ]
        for (index, box) in boxes.enumerated() {
            expectBounds(flat[index].path.bounds, equal: box, tolerance: 0.01)
            expectBounds(deep[index].path.bounds, equal: box, tolerance: 0.01)
        }
    }

    // SwiftDraw fork change. A group reuses one union while preserving the source
    // and class of every clipped path, including when the contours coincide.
    @Test
    func userSpaceClipSharesTheUnionWithinOneGroup() throws {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return }
        let member = LayerTree.ClipShape(
            shape: .rect(within: .init(x: 8, y: 0, width: 12, height: 80), radii: .zero),
            transform: .identity
        )
        let members = Array(repeating: member, count: 24)
        let paths = (0..<8).map { index in
            let rect = LayerTree.Rect(x: 0, y: Float(index * 10), width: 30, height: 8)
            return SFSymbolRenderer.SymbolPath(
                class: "row-\(index)",
                path: .makeRect(within: rect, radii: .zero),
                source: [index]
            )
        }
        func clipped(_ paths: [SFSymbolRenderer.SymbolPath]) -> [SFSymbolRenderer.SymbolPath] {
            SFSymbolRenderer.applyClip(
                to: paths,
                clipShapes: members,
                clipRule: .evenodd,
                clipUnits: .userSpaceOnUse,
                ctm: .identity
            )
        }
        var limits = SVG.Limits.untrusted
        limits.maxWork = 2_500
        let result = try SVGExecution.run(limits: limits) { clipped(paths) }
        #expect(result.map(\.source) == paths.map(\.source))
        #expect(result.map(\.class) == paths.map(\.class))
        for (index, item) in result.enumerated() {
            let expected = LayerTree.Rect(x: 8, y: Float(index * 10), width: 12, height: 8)
            expectBounds(item.path.bounds, equal: expected, tolerance: 0.01)
        }
        #expect(throws: SVG.LimitError(resource: .work, limit: limits.maxWork)) {
            try SVGExecution.run(limits: limits) {
                for path in paths { _ = clipped([path]) }
            }
        }
    }

    @Test
    func boundingBoxClipStillDependsOnEachPath() throws {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return }
        let member = LayerTree.ClipShape(
            shape: .rect(within: .init(x: 0.25, y: 0.25, width: 0.5, height: 0.5), radii: .zero),
            transform: .identity
        )
        let boxes: [LayerTree.Rect] = [
            .init(x: 10, y: 10, width: 40, height: 20),
            .init(x: 90, y: 40, width: 80, height: 40),
        ]
        let result = try SVGExecution.run(limits: .untrusted) {
            SFSymbolRenderer.applyClip(
                to: boxes.map { .init(class: nil, path: .makeRect(within: $0, radii: .zero)) },
                clipShapes: [member],
                clipRule: nil,
                clipUnits: .objectBoundingBox,
                ctm: .identity
            )
        }
        try #require(result.count == 2)
        expectBounds(result[0].path.bounds, equal: .init(x: 20, y: 15, width: 20, height: 10), tolerance: 0.01)
        expectBounds(result[1].path.bounds, equal: .init(x: 110, y: 50, width: 40, height: 20), tolerance: 0.01)
    }

    @Test
    func disjointClipsSkipBooleanWorkAndGeneratedSegments() throws {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return }
        let path = LayerTree.Path.makeRect(within: .init(x: 0, y: 0, width: 40, height: 20), radii: .zero)
        func clipped(at x: Float) -> [SFSymbolRenderer.SymbolPath] {
            let clip = LayerTree.Shape.rect(within: .init(x: x, y: 5, width: 15, height: 10), radii: .zero)
            return SFSymbolRenderer.applyClip(
                to: [.init(class: nil, path: path)],
                clipShapes: [.init(shape: clip, transform: .identity)],
                clipRule: nil,
                clipUnits: .userSpaceOnUse,
                ctm: .identity
            )
        }
        var limits = SVG.Limits.untrusted
        limits.maxWork = 30
        limits.maxPathSegments = 1
        let outside = try SVGExecution.run(limits: limits) { clipped(at: 50) }
        #expect(outside.isEmpty)
        #expect(throws: SVG.LimitError(resource: .work, limit: 30)) {
            try SVGExecution.run(limits: limits) { clipped(at: 5) }
        }
        limits.maxWork = 100
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 1)) {
            try SVGExecution.run(limits: limits) { clipped(at: 5) }
        }
    }

    // MARK: - Full pipeline smoke (renders to SF Symbol template)

    @Test
    func strokeUnionsAndExpansionRespectTheOperationLimits() throws {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return }
        let data = (0..<16).map { "M\($0 * 12) 0h10v10h-10Z" }.joined()
        let svg = try DOM.SVG.parse(
            """
            <svg width="200" height="30" xmlns="http://www.w3.org/2000/svg">
              <path fill="red" stroke="blue" d="\(data)"/>
            </svg>
            """
        )
        let layer = LayerTree.Builder(svg: svg).makeLayer()
        let full = try SVGExecution.run(limits: .untrusted) { SFSymbolRenderer.getSymbolPaths(for: layer) }
        try #require(full.count == 1)
        #expect(full[0].path.subpaths.count == 16)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 600
        #expect(throws: SVG.LimitError(resource: .work, limit: 600)) {
            try SVGExecution.run(limits: limits) { SFSymbolRenderer.getSymbolPaths(for: layer) }
        }
        limits.maxWork = SVG.Limits.untrusted.maxWork
        limits.maxPathSegments = 1
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 1)) {
            try SVGExecution.run(limits: limits) { SFSymbolRenderer.getSymbolPaths(for: layer) }
        }
    }

    @Test func fullPipelineClipCircleEmitsThreeWeightVariants() throws {
        let url = try Bundle.test.url(forResource: "clip-circle.svg")
        let template = try SFSymbolTemplate.parse(SFSymbolRenderer.render(fileURL: url))
        #expect(template.regular.contents.paths.count == 1)
        #expect(template.ultralight.contents.paths.count == 1)
        #expect(template.black.contents.paths.count == 1)
    }

    @Test func fullPipelineClipFullyOutsideThrowsNoValidContent() throws {
        let url = try Bundle.test.url(forResource: "clip-outside.svg")
        #expect(throws: (any Error).self) {
            try SFSymbolRenderer.render(fileURL: url)
        }
    }

    // MARK: - Layer-level coverage

    @Test func builderSetsClipUnitsUserSpaceOnUseByDefault() throws {
        let svg = try DOM.SVG.parse(
            #"""
            <svg width="10" height="10" xmlns="http://www.w3.org/2000/svg">
              <defs>
                <clipPath id="d"><rect x="0" y="0" width="5" height="5"/></clipPath>
              </defs>
              <rect x="0" y="0" width="10" height="10" fill="black" clip-path="url(#d)"/>
            </svg>
            """#
        )
        let layer = LayerTree.Builder(svg: svg).makeLayer()
        let clipped = try #require(firstClippedLayer(in: layer))
        #expect(clipped.clipUnits == .userSpaceOnUse)
    }

    // MARK: - Helpers

    private func makeSymbolPaths(forResource named: String) throws -> [SFSymbolRenderer.SymbolPath] {
        let url = try Bundle.test.url(forResource: named)
        let svg = try DOM.SVG.parse(fileURL: url)
        return SFSymbolRenderer.getPaths(for: svg) ?? []
    }

    private func expectBounds(
        _ actual: LayerTree.Rect,
        equal expected: LayerTree.Rect,
        tolerance: LayerTree.Float,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            actual.minX.isApproximately(expected.minX, tolerance: tolerance),
            "minX",
            sourceLocation: sourceLocation
        )
        #expect(
            actual.minY.isApproximately(expected.minY, tolerance: tolerance),
            "minY",
            sourceLocation: sourceLocation
        )
        #expect(
            actual.width.isApproximately(expected.width, tolerance: tolerance),
            "width",
            sourceLocation: sourceLocation
        )
        #expect(
            actual.height.isApproximately(expected.height, tolerance: tolerance),
            "height",
            sourceLocation: sourceLocation
        )
    }

    private func firstClippedLayer(in layer: LayerTree.Layer) -> LayerTree.Layer? {
        if !layer.clip.isEmpty { return layer }
        for c in layer.contents {
            if case .layer(let inner) = c, let hit = firstClippedLayer(in: inner) {
                return hit
            }
        }
        return nil
    }
}
#endif

private extension DOM.SVG {
    static func parse(_ text: String, filename: String = #filePath) throws -> DOM.SVG {
        let element = try XML.SAXParser.parse(data: text.data(using: .utf8)!)
        let parser = XMLParser(options: [], filename: filename)
        return try parser.parseSVG(element)
    }
}

private extension SFSymbolRenderer {

    static func render(fileURL: URL) throws -> String {
        let renderer = SFSymbolRenderer(
            size: .small,
            options: [],
            insets: .init(),
            insetsUltralight: .init(),
            insetsBlack: .init(),
            precision: 3,
            isLegacyInsets: false
        )
        return try renderer.render(regular: fileURL, ultralight: nil, black: nil)
    }

    static func render(svg: DOM.SVG) throws -> String {
        let renderer = SFSymbolRenderer(
            size: .small,
            options: [],
            insets: .init(),
            insetsUltralight: .init(),
            insetsBlack: .init(),
            precision: 3,
            isLegacyInsets: false
        )
        return try renderer.render(default: svg, ultralight: nil, black: nil)
    }
}
