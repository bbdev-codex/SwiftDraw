// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreePointCapTests {
    private func commands(_ body: String) throws -> [RendererCommand<LayerTreeProvider.Types>] {
        let document = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="48" height="24">
                  <g fill="none" stroke="green" stroke-width="8" stroke-linecap="square">\(body)</g>
                </svg>
                """
        )
        let layer = LayerTree.Builder(svg: document).makeLayer()
        let generator = LayerTree.CommandGenerator(provider: LayerTreeProvider(), size: .zero, options: .default)
        return generator.renderCommands(for: layer, colorConverter: .default)
    }

    private func strokes(_ body: String) throws -> [[LayerTree.Path.Segment]] {
        try commands(body).compactMap {
            guard case let .stroke(shapes) = $0 else { return nil }
            return shapes.flatMap(\.path.segments)
        }
    }

    @Test(
        arguments: [
            #"<line x1="12" y1="12" x2="12" y2="12"/>"#,
            #"<polyline points="12,12 12,12 12,12"/>"#,
            #"<polygon points="12,12 12,12 12,12"/>"#,
            #"<path d="M12 12Z"/>"#,
            #"<path d="M12 12l0 0l0 0"/>"#,
            #"<path d="M12 12C12 12 12 12 12 12"/>"#,
        ]
    )
    func squareCapUsesAnAxisAlignedStroke(_ geometry: String) throws {
        let paths = try strokes(geometry)
        #expect(paths == [[.move(to: .init(8, 12)), .line(to: .init(16, 12))]])
    }

    @Test
    func mixedPathKeepsItsRegularStrokeAndSkipsMoveOnlySubpaths() throws {
        let paths = try strokes(#"<path d="M4 4 M12 12L12 12 M24 8 L32 16 M40 12Z"/>"#)
        #expect(paths.count == 2)
        #expect(paths.first?.suffix(2) == [.move(to: .init(24, 8)), .line(to: .init(32, 16))])
        #expect(
            paths.last == [
                .move(to: .init(8, 12)), .line(to: .init(16, 12)),
                .move(to: .init(36, 12)), .line(to: .init(44, 12)),
            ]
        )
    }

    @Test
    func squareCapRespectsTheInitialDashPhase() throws {
        let gap = try strokes(#"<path d="M12 12L12 12" stroke-dasharray="3 8" stroke-dashoffset="5"/>"#)
        let on = try strokes(#"<path d="M12 12L12 12" stroke-dasharray="1 8" stroke-dashoffset="0"/>"#)
        #expect(gap.isEmpty)
        #expect(on == [[.move(to: .init(8, 12)), .line(to: .init(16, 12))]])
    }

    @Test(arguments: ["round", "butt"])
    func otherLineCapsKeepTheOriginalGeometry(_ cap: String) throws {
        let paths = try strokes(#"<path d="M12 12L12 12" stroke-linecap="\#(cap)"/>"#)
        #expect(paths == [[.move(to: .init(12, 12)), .line(to: .init(12, 12))]])
    }
}

#if canImport(CoreGraphics)
import CoreGraphics

struct CGPointCapTests {
    private func alpha(_ path: String) throws -> (Int, Int) -> UInt8 {
        let doc = try #require(
            SVG(
                xml: """
                    <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">
                      <path fill="none" stroke="green" stroke-opacity="0.5" stroke-width="8"
                            stroke-linecap="square" d="\(path)"/>
                    </svg>
                    """
            )
        )
        let context = try #require(
            CGContext(
                data: nil,
                width: 24,
                height: 24,
                bitsPerComponent: 8,
                bytesPerRow: 96,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            )
        )
        context.clear(CGRect(x: 0, y: 0, width: 24, height: 24))
        try context.draw(doc, limits: .untrusted)
        let buffer = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        let pixels = Array(UnsafeBufferPointer(start: buffer, count: 24 * 96))
        return { x, y in pixels[96 * y + 4 * x + 3] }
    }

    @Test
    func halfOpacitySquareHasSharpCornersAndExactBounds() throws {
        let pixel = try alpha("M12 12L12 12")
        #expect((127...128).contains(pixel(8, 8)))
        #expect((127...128).contains(pixel(15, 15)))
        #expect(pixel(12, 7) == 0)
        #expect(pixel(16, 12) == 0)
    }

    @Test
    func overlapWithOrdinarySegmentIsPaintedOnce() throws {
        let pixel = try alpha("M6 12H18 M12 12L12 12")
        #expect((127...128).contains(pixel(12, 12)))
        #expect(pixel(12, 12) == pixel(5, 12))
    }
}
#endif
