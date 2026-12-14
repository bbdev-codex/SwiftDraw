// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

struct SVGDirectionTests {
    @Test
    func anchorsFollowTheCascadedDirection() throws {
        let svg = try #require(
            SVG(
                xml: """
                    <svg width="320" height="240" xmlns="http://www.w3.org/2000/svg">
                      <style>.inherited { direction: rtl; }</style>
                      <g class="inherited" font-family="Helvetica" font-size="22">
                        <text x="160" y="32" text-anchor="start">مرحبا بالعالم</text>
                        <text x="160" y="72" text-anchor="end">שלום עולם</text>
                        <text x="160" y="112" text-anchor="middle">שלום עולם</text>
                        <text x="160" y="152" direction="ltr">Hello</text>
                        <text x="160" y="192" text-anchor="end"><tspan direction="ltr">Hello</tspan></text>
                        <text x="160" y="232" direction="ltr" style="direction: rtl">Hello</text>
                      </g>
                    </svg>
                    """
            )
        )
        let context = try #require(
            CGContext(
                data: nil,
                width: 320,
                height: 240,
                bitsPerComponent: 8,
                bytesPerRow: 320,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        )
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
        context.translateBy(x: 0, y: 240)
        context.scaleBy(x: 1, y: -1)
        context.draw(svg)
        let gray = try #require(context.data?.assumingMemoryBound(to: UInt8.self))
        func ink(_ line: Int, _ range: Range<Int>) -> Int {
            var count = 0
            for row in (line * 40)..<(line * 40 + 40) {
                for x in range where gray[row * 320 + x] < 180 { count += 1 }
            }
            return count
        }
        for line in [0, 4, 5] {
            #expect(ink(line, 0..<158) > 90)
            #expect(ink(line, 162..<320) == 0)
        }
        for line in [1, 3] {
            #expect(ink(line, 0..<158) == 0)
            #expect(ink(line, 162..<320) > 90)
        }
        #expect(ink(2, 0..<158) > 60)
        #expect(ink(2, 162..<320) > 60)
    }
}
#endif
