// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct CGStrokeCurveTests {
    private func coverage(_ data: String, scale: Int, viewport: Int = 200, flipped: Bool = false) throws -> [UInt8] {
        let doc = try #require(
            SVG(
                xml: """
                    <svg xmlns="http://www.w3.org/2000/svg" width="200" height="200">
                      <path d="\(data)" fill="none" stroke="black" stroke-width="20" stroke-linejoin="bevel"/>
                    </svg>
                    """
            )
        )
        let size = viewport * scale
        let context = try #require(
            CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            )
        )
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        context.clear(rect)
        if flipped {
            context.translateBy(x: 0, y: CGFloat(size))
            context.scaleBy(x: 1, y: -1)
        }
        try context.draw(doc, in: rect, limits: .untrusted)
        let pixels = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        return (0..<(size * size)).map { index in
            let row = index / size
            // Bitmap row zero is at the top, while an unflipped Core Graphics origin is at the bottom.
            let pixel = flipped ? index : (size - row - 1) * size + index % size
            return pixels[pixel * 4 + 3]
        }
    }

    @Test
    func subdivisionReservesEachExtraSegmentBeforeAppending() throws {
        let path = CGMutablePath()
        let start = CGPoint(x: 20, y: 160)
        let end = CGPoint(x: 160.1, y: 20)
        path.move(to: start)
        func addCurve() -> Bool {
            path.addSVGCubic(to: end, control1: CGPoint(x: 20.1, y: 160), control2: CGPoint(x: 160, y: 20))
        }
        var limits = SVG.Limits.untrusted
        limits.maxPathSegments = 1
        #expect(throws: SVG.LimitError(resource: .pathSegments, limit: 1)) {
            _ = try SVGExecution.run(limits: limits, addCurve)
        }
        #expect(path.currentPoint == start)
        limits.maxPathSegments = 2
        #expect(try SVGExecution.run(limits: limits, addCurve))
        #expect(path.currentPoint == end)
        let segments = path.segments()
        #expect(segments.count == 4)
        guard case .cubic(let first, _, _) = segments[1],
            case .cubic(_, let last, _) = segments.last
        else {
            Issue.record("The subdivided curve must retain its cubic tangents")
            return
        }
        #expect(first.y == start.y)
        #expect(first.x > start.x)
        #expect(last.y == end.y)
        #expect(last.x < end.x)
    }

    @Test(arguments: [false, true])
    func coverageUsesAuthoredCoordinates(_ flipped: Bool) throws {
        let horizontal = try coverage("M20 20H80", scale: 1, flipped: flipped)
        #expect(horizontal[20 * 200 + 50] == 255)
        #expect(horizontal[180 * 200 + 50] == 0)
    }

    @Test(arguments: [1, 2, 3])
    func nearlyStraightCubicKeepsFlatEnds(_ scale: Int) throws {
        let curve = try coverage("M20 160C20.0001 160 160 20 160.0001 20", scale: scale)
        let line = try coverage("M20 160L160 20", scale: scale)
        // A displacement of 0.0001 units can only affect the antialiased fringe.
        let different = zip(curve, line).count { abs(Int($0.0) - Int($0.1)) > 128 }
        #expect(different <= 4 * scale)
    }

    @Test(arguments: [1, 2, 3])
    func shortEndpointTangentsDoNotCreateSpikes(_ scale: Int) throws {
        let line = try coverage("M20 160C20.1 160 160 20 160.1 20", scale: scale)
        let start = line.prefix(8 * scale * 200 * scale)
        let end = line.suffix(20 * scale * 200 * scale)
        #expect(start.allSatisfy { $0 == 0 })
        #expect(end.allSatisfy { $0 == 0 })
    }

    @Test(arguments: [false, true])
    func shortTangentOnFractionalViewportKeepsTheEntireJoin(_ flipped: Bool) throws {
        // A viewBox-only document is often fitted to 150 points. At 2x that gives a scale of 1.5.
        let stroke = try coverage("M175 15C175 30 175.1 175 175 175H15", scale: 2, viewport: 150, flipped: flipped)
        let interior = (241..<270).flatMap { y in stroke[(y * 300 + 249)..<(y * 300 + 257)] }
        #expect(interior.allSatisfy { $0 == 255 })
        #expect(stroke.suffix(18 * 300).allSatisfy { $0 == 0 })
    }

    @Test(arguments: [1, 2, 3])
    func almostStationaryJoinHasNoGapOrSpike(_ scale: Int) throws {
        let stroke = try coverage("M175 15C175 30 175.1 175 175 175H15", scale: scale)
        let size = 200 * scale
        let interior = (160 * scale..<180 * scale).flatMap { y in
            stroke[(y * size + 166 * scale)..<(y * size + 172 * scale)]
        }
        #expect(interior.allSatisfy { $0 == 255 })
        #expect(stroke.suffix(12 * scale * size).allSatisfy { $0 == 0 })
    }
}
#endif
