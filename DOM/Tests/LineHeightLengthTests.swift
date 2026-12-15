// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDrawDOM
import Testing

struct LineHeightLengthTests {
    private func parse(_ body: String, root: String = "") throws -> DOM.SVG {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="400" height="200" font-size="20" \(root)>
              \(body)
            </svg>
            """
        return try DOM.SVG.parse(data: Data(xml.utf8))
    }

    @Test(arguments: [
        ("1.5", Float(18)), ("150%", 30), ("1.5em", 30), ("2ch", 20),
        ("1.5rem", 30), ("6.25vw", 25), ("12.5vh", 25), ("24px", 24), ("12.7Q", 12),
    ])
    func inheritancePreservesNumbersAndComputesLengths(_ height: String, _ length: Float) throws {
        let svg = try parse(
            """
            <g style="line-height:\(height)">
              <rect font-size="12" width="1lh" height="1rlh"/>
            </g>
            """,
            root: #"style="line-height:1.5""#
        )
        let group = try #require(svg.childElements.first as? DOM.Group)
        let rect = try #require(group.childElements.first as? DOM.Rect)
        #expect(rect.width == length)
        #expect(rect.height == 30)
    }

    @Test
    func lineHeightIsAStylePropertyAndIgnoresBareXMLAttributes() throws {
        let svg = try parse(
            """
            <style>.big { line-height: 32px !important }</style>
            <rect class="big" style="line-height:42px" width="1lh" height="1rlh"/>
            <rect line-height="50" font-size="12" width="1lh" height="1rlh"/>
            <rect style="line-height:22px;line-height:-3" width="1lh" height="1rlh"/>
            """,
            root: #"line-height="50" style="line-height:1.5""#
        )
        let rects = svg.childElements.compactMap { $0 as? DOM.Rect }
        #expect(rects.map(\.width) == [32, 18, 22])
        #expect(rects.map(\.height) == [30, 30, 30])
    }

    @Test
    func lineHeightAndFontSizeDoNotResolveAgainstThemselves() throws {
        let svg = try parse(
            """
            <rect style="font-size:12px;line-height:2lh" width="1lh" height="1rlh"/>
            <rect style="font-size:1lh" width="1em" height="1lh"/>
            <rect style="font-size:1rlh;line-height:150%" width="1em" height="1lh"/>
            """,
            root: #"style="line-height:1.5""#
        )
        let rects = svg.childElements.compactMap { $0 as? DOM.Rect }
        #expect(rects.map(\.width) == [60, 30, 30])
        #expect(rects.map(\.height) == [30, 45, 45])
    }

    @Test
    func normalUsesAPortableApproximationAndTheShorthandResetsIt() throws {
        let svg = try parse(
            """
            <rect style="font:12px/19px serif" width="1lh" height="1rlh"/>
            <rect style="font:20px serif" width="1lh" height="1rlh"/>
            <rect style="font-size:15px;line-height:normal" width="1lh" height="1rlh"/>
            """,
            root: #"style="line-height:2rem""#
        )
        let rects = svg.childElements.compactMap { $0 as? DOM.Rect }
        #expect(rects.map(\.width) == [19, 24, 18])
        #expect(rects.map(\.height) == [40, 40, 40])
    }

    @Test(arguments: ["1lh", "1rlh"])
    func rootHeightCanReferToTheInitialLineSize(_ value: String) throws {
        let svg = try parse(
            #"<rect width="1lh" height="1rlh"/>"#,
            root: #"style="line-height:\#(value)""#
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(abs(rect.width - 19.2) < 0.001)
        #expect(abs(rect.height - 19.2) < 0.001)
    }

    @Test
    func explicitInheritanceWinsTheCascadeAndContainerFontsReachDefinitions() throws {
        let svg = try parse(
            """
            <style>rect { line-height: 17px } .defs { line-height: 1.5 }</style>
            <defs class="defs" font-size="10">
              <linearGradient id="ramp" gradientUnits="userSpaceOnUse" x1="1lh" x2="1rlh"/>
            </defs>
            <rect style="line-height:inherit" width="1lh" height="1rlh"/>
            <rect style="line-height:unset" width="1lh" height="1rlh"/>
            <rect style="line-height:initial" width="1lh" height="1rlh"/>
            <rect style="line-height:0" width="1lh" height="1rlh"/>
            """,
            root: #"style="line-height:40px""#
        )
        let rects = svg.childElements.compactMap { $0 as? DOM.Rect }
        #expect(rects.map(\.width) == [40, 40, 24, 0])
        #expect(rects.map(\.height) == [40, 40, 40, 40])
        let gradient = try #require(svg.defs.linearGradients.first)
        #expect(gradient.x1 == 15)
        #expect(gradient.x2 == 40)
    }

    @Test(arguments: ["-2", "-1px", "nan", "1e500", "1  em", "0xff", "2.5pxpx", "-8%", "0x1.2p3"])
    func invalidLineHeightDoesNotResetAnEarlierValue(_ value: String) throws {
        let svg = try parse(
            #"<rect style="line-height:25px;line-height:\#(value)" width="1lh" height="1em"/>"#
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.width == 25)
    }

    @Test(arguments: ["-1", "0xff", "inherit", "15pxpx", "-5%", "1e600"])
    func anInvalidShorthandCannotReplaceThePreviousSizeOrHeight(_ height: String) throws {
        let svg = try parse(
            #"<rect style="font:12px/25px serif;font:18px/\#(height) serif" width="1em" height="1lh"/>"#
        )
        let rect = try #require(svg.childElements.first as? DOM.Rect)
        #expect(rect.width == 12)
        #expect(rect.height == 25)
    }

    @Test
    func spansAndNestedDrawingsRestoreTheEnclosingLineHeight() throws {
        let svg = try parse(
            """
            <svg width="180" height="70" style="line-height:14px">
              <rect width="1lh" height="1rlh"/>
            </svg>
            <text style="line-height:11px" x="1lh" y="1rlh">S<tspan x="2lh">T</tspan></text>
            <rect width="1lh" height="1rlh"/>
            """,
            root: #"style="line-height:1.5""#
        )
        try #require(svg.childElements.count == 3)
        let nested = try #require(svg.childElements.first as? DOM.SVG)
        let inner = try #require(nested.childElements.first as? DOM.Rect)
        #expect(inner.width == 14)
        #expect(inner.height == 30)
        let text = try #require(svg.childElements[1] as? DOM.Text)
        #expect(text.x == 11)
        #expect(text.y == 30)
        let outer = try #require(svg.childElements.last as? DOM.Rect)
        #expect(outer.width == 30)
        #expect(outer.height == 30)
    }
}
