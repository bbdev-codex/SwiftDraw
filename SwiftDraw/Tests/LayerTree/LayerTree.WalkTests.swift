// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

#if !canImport(Darwin)
import Synchronization
#endif

struct LayerTreeWalkTests {
    private func document(_ body: String) throws -> DOM.SVG {
        try DOM.SVG.parse(xml: "<svg width='160' height='160'>\(body)</svg>")
    }

    private func widths(in root: LayerTree.Layer) -> [Float] {
        var result = [Float]()
        var stack: [LayerTree.Layer.Contents] = [.layer(root)]
        while let next = stack.popLast() {
            switch next {
            case .layer(let layer): stack.append(contentsOf: layer.contents.reversed())
            case .shape(let shape, _, _): result.append(shape.bounds?.width ?? .nan)
            default: break
            }
        }
        return result
    }

    @Test
    func sharedUseTargetsAndSwitchesResumeTheirOwnSiblings() throws {
        let xml = """
            <defs>
              <g id="group">
                <rect width="2" height="1"/>
                <switch>
                  <rect width="19" height="1" systemLanguage="fr"/>
                  <use href="#item"/>
                  <rect width="20" height="1"/>
                </switch>
                <rect width="4" height="1"/>
              </g>
              <rect id="item" width="3" height="1"/>
            </defs>
            <rect width="1" height="1"/>
            <use href="#group"/>
            <rect width="5" height="1"/>
            <switch><use href="#group"/><rect width="21" height="1"/></switch>
            <rect width="6" height="1"/>
            """
        let builder = LayerTree.Builder(svg: try document(xml), languages: ["en"])
        let actual = widths(in: builder.makeLayer())
        let expected: [Float] = [1, 2, 3, 4, 5, 2, 3, 4, 6]
        #expect(actual.elementsEqual(expected, by: { $0.isApproximately($1, tolerance: 0.001) }))
        #expect(builder.recursion.instance.isEmpty)
        #expect(builder.embeddedDocumentDepth == 1)
    }

    private func references(_ depth: Int) -> String {
        let defs = (1..<depth).map {
            "<g id='u\($0)'><switch><use href='#u\($0 - 1)'/></switch></g>"
        }.joined()
        return """
            <defs>
              <g id="u0"><switch><rect width="7" height="4"/></switch></g>
              \(defs)
            </defs>
            <use href="#u\(depth - 1)"/>
            """
    }

    @Test
    func abandonedReferenceAndSwitchFramesReleaseTheirGuards() throws {
        let builder = LayerTree.Builder(svg: try document(references(16)))
        var limits = SVG.Limits.untrusted
        limits.maxLayers = 48
        #expect(throws: SVG.LimitError(resource: .layers, limit: 48)) {
            try SVGExecution.run(limits: limits) { _ = builder.makeLayer() }
        }
        #expect(builder.recursion.instance.isEmpty)
        #expect(builder.embeddedDocumentDepth == 1)
        limits.maxLayers = 50
        let layer = try SVGExecution.run(limits: limits) { builder.makeLayer() }
        let shapes = widths(in: layer)
        try #require(shapes.count == 1)
        #expect(shapes[0].isApproximately(7, tolerance: 0.001))
    }

    @Test(arguments: [true, false])
    func branchAndInstanceDepthAreStillIndependent(limitUses: Bool) throws {
        let builder = LayerTree.Builder(svg: try document(references(16)))
        var limits = SVG.Limits.untrusted
        if limitUses {
            limits.maxReferenceDepth = 15
        } else {
            limits.maxRecursiveDepth = 15
        }
        let error = SVG.LimitError(resource: limitUses ? .referenceDepth : .recursiveDepth, limit: 15)
        #expect(throws: error) {
            try SVGExecution.run(limits: limits) { _ = builder.makeLayer() }
        }
        #expect(builder.recursion.instance.isEmpty)
        #expect(builder.embeddedDocumentDepth == 1)
    }

    @Test(arguments: ["systemLanguage", "requiredExtensions"])
    func rejectedSwitchChildrenStillChargeEachInstanceForConditions(_ attribute: String) throws {
        let values = String(repeating: "zz, ", count: 512)
        let svg = try document(
            """
            <defs>
              <switch id="s">
                <rect \(attribute)="\(values)" width="2" height="2"/>
                <rect width="1" height="1"/>
              </switch>
            </defs>
            <use href="#s"/>
            <use href="#s"/>
            """
        )
        var limits = SVG.Limits.untrusted
        limits.maxWork = 3_000
        #expect(throws: SVG.LimitError(resource: .work, limit: 3_000)) {
            _ = try SVGExecution.run(limits: limits) { LayerTree.Builder(svg: svg, languages: ["en"]).makeLayer() }
        }
        limits.maxWork = 10_000
        let result = try SVGExecution.run(limits: limits) { LayerTree.Builder(svg: svg, languages: ["en"]).makeLayer() }
        let actual = widths(in: result)
        try #require(actual.count == 2)
        #expect(actual.allSatisfy { $0.isApproximately(1, tolerance: 0.001) })
    }

    @Test
    func clipWorkFailureDoesNotPoisonAnIndependentLookup() throws {
        let builder = LayerTree.Builder(
            svg: try document(
                """
                <clipPath id="a"><rect width="10" height="10" clip-path="url(#b)"/></clipPath>
                <clipPath id="b"><rect width="5" height="10"/></clipPath>
                """
            )
        )
        var limits = SVG.Limits.untrusted
        limits.maxWork = 18
        #expect(throws: SVG.LimitError(resource: .work, limit: 18)) {
            try SVGExecution.run(limits: limits) { _ = builder.makeClip(id: "a", bounds: { nil }) }
        }
        #expect(builder.activeClips.count == 0)
        guard case .mask(let mask) = builder.makeClip(id: "a", bounds: { nil }) else {
            Issue.record("Expected the clipped member")
            return
        }
        #expect(Self.countShapes(in: mask).shapes == 1)
        #expect(builder.activeClips.count == 0)
    }

    enum Chain: CaseIterable, Sendable {
        case mask, filter, pattern, strokePattern, marker, clippedMarker, clippedMember, image
        #if canImport(CoreText)
        case textPattern, textStrokePattern, verticalPattern, pathPattern
        #endif

        func source(_ depth: Int) -> String {
            var target = "<rect width='1' height='1' fill='red'/>"
            var definitions = ""
            if self == .clippedMarker || self == .clippedMember {
                // Clip paths have their own depth guard. A legal leaf can use all
                // of it with the marker and switch scopes still active.
                for index in 0..<depth {
                    let next = index == 0 ? "" : " clip-path='url(#c\(index - 1))'"
                    let units = index == 0 && self == .clippedMarker ? " clipPathUnits='objectBoundingBox'" : ""
                    let group = self == .clippedMarker ? next : ""
                    let member = self == .clippedMember ? next : ""
                    definitions += """
                        <clipPath id="c\(index)"\(units)\(group)><rect width="1" height="1"\(member)/></clipPath>
                        """
                }
                if self == .clippedMarker {
                    target = String(repeating: "<g>", count: 30) + target + String(repeating: "</g>", count: 30)
                }
                target = "<g clip-path='url(#c\(depth - 1))'>\(target)</g>"
            }
            for index in 0..<depth {
                let id = "r\(index)"
                let choice = "<switch>\(target)</switch>"
                switch self {
                case .mask:
                    definitions += "<mask id='\(id)'>\(choice)</mask>"
                    target = "<rect width='8' height='8' mask='url(#\(id))'/>"
                case .filter:
                    definitions += "<g id='\(id)'>\(choice)</g>"
                    definitions += "<filter id='f\(id)'><feImage href='#\(id)'/></filter>"
                    target = "<rect width='8' height='8' filter='url(#f\(id))'/>"
                case .pattern, .strokePattern:
                    definitions += "<pattern id='\(id)' width='1' height='1'>\(choice)</pattern>"
                    let property = self == .pattern ? "fill" : "stroke"
                    target = "<rect width='8' height='8' \(property)='url(#\(id))'/>"
                #if canImport(CoreText)
                case .textPattern, .textStrokePattern, .verticalPattern, .pathPattern:
                    definitions += "<pattern id='\(id)' width='1' height='1'>\(choice)</pattern>"
                    let property = self == .textStrokePattern ? "stroke" : "fill"
                    let position = self == .verticalPattern ? "x='4' writing-mode='vertical-rl'" : "y='7'"
                    if self == .pathPattern && index == 0 { definitions += "<path id='line' d='M0 7H8'/>" }
                    let glyph = self == .pathPattern ? "<textPath href='#line'>H</textPath>" : "H"
                    target = "<text \(position) font-size='7' \(property)='url(#\(id))'>\(glyph)</text>"
                #endif
                case .image:
                    let source = "<svg width='8' height='8'>\(target)</svg>"
                    let uri = "data:image/svg+xml;base64," + Data(source.utf8).base64EncodedString()
                    target = "<rect width='8' height='8'/><image width='8' height='8' href='\(uri)'/>"
                case .marker, .clippedMarker, .clippedMember:
                    definitions += "<marker id='\(id)'>\(choice)</marker>"
                    target = "<path d='M0 0L2 2' marker-end='url(#\(id))'/>"
                }
            }
            return "<svg width='8' height='8'><defs>\(definitions)</defs>\(target)</svg>"
        }
    }

    private struct Counts: Sendable {
        var shapes = 0
        var silhouettes = 0
    }

    private static func countShapes(in layer: LayerTree.Layer) -> Counts {
        var pending: [(LayerTree.Layer.Contents, Bool)] = [(.layer(layer), false)]
        var count = Counts()
        while let (next, clipping) = pending.popLast() {
            switch next {
            case .layer(let group):
                if let mask = group.mask { pending.append((.layer(mask), clipping || group.maskIsClip)) }
                for image in group.filterImages.values { pending.append((.layer(image), clipping)) }
                for child in group.contents { pending.append((child, clipping)) }
            case .shape(_, let stroke, let paint):
                if clipping { count.silhouettes += 1 } else { count.shapes += 1 }
                if case .pattern(let pattern) = paint.fill {
                    for child in pattern.contents { pending.append((child, clipping)) }
                }
                if case .pattern(let pattern) = stroke.color {
                    for child in pattern.contents { pending.append((child, clipping)) }
                }
            default: break
            }
        }
        return count
    }

    #if canImport(CoreText)
    @Test
    func separateTextPaintsShareOneReferenceBudgetAndReleaseTheirGuards() throws {
        let svg = try document(
            """
            <defs>
              <pattern id="p" width="1" height="1"><rect width="1" height="1"/></pattern>
            </defs>
            <text y="20"><tspan fill="url(#p)">A</tspan><tspan fill="none" stroke="url(#p)">B</tspan></text>
            <rect width="4" height="4" fill="url(#p)"/>
            """
        )
        let builder = LayerTree.Builder(svg: svg)
        var limits = SVG.Limits.untrusted
        limits.maxReferenceDepth = 1
        limits.maxReferences = 2
        #expect(throws: SVG.LimitError(resource: .references, limit: 2)) {
            try SVGExecution.run(limits: limits) { _ = builder.makeLayer() }
        }
        #expect(builder.embeddedDocumentDepth == 1)
        limits.maxReferences = 3
        let layer = try SVGExecution.run(limits: limits) { builder.makeLayer() }
        #expect(Self.countShapes(in: layer).shapes == 6)
        #expect(builder.embeddedDocumentDepth == 1)
    }
    #endif

    @Test(arguments: Chain.allCases)
    func paintServerChainFitsAWorkerStack(_ kind: Chain) throws {
        let xml = kind.source(16)
        let outcome = Mutex<Result<Counts, any Swift.Error>?>(nil)
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            let result = Result {
                try SVGExecution.run(limits: .untrusted) {
                    let svg = try DOM.SVG.parse(xml: xml)
                    let root = LayerTree.Builder(svg: svg).makeLayer()
                    let generator = LayerTree.CommandGenerator(
                        provider: LayerTreeProvider(),
                        size: .init(8, 8),
                        options: .default
                    )
                    guard !generator.renderCommands(for: root, colorConverter: .default).isEmpty else {
                        return Counts()
                    }
                    return Self.countShapes(in: root)
                }
            }
            outcome.withLock { $0 = result }
            done.signal()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        try #require(done.wait(timeout: .now() + 30) == .success)
        let result = try #require(outcome.withLock { $0 })
        let count = try result.get()
        #expect(count.shapes == 17)
        // One vector clip at the bottom and fifteen single-shape intersections.
        #expect(count.silhouettes == (kind == .clippedMarker || kind == .clippedMember ? 15 : 0))
    }
}
