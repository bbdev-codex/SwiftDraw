//
//  Parser.XML.TextTests
//  SwiftDraw
//
//  Created by Simon Whitty on 31/12/16.
//  Copyright 2020 Simon Whitty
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

// SwiftDraw fork change. Check invalid path offsets and units.

import Foundation
import Testing
@testable import SwiftDrawDOM

struct ParserXMLTextPathTests {

    private func parseText(_ body: String) throws -> DOM.Text? {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="100">
                  \(body)
                </svg>
                """
        )
        return svg.childElements.compactMap { $0 as? DOM.Text }.first
    }

    private func parseTextPath(_ attributes: String, _ content: String = "abc") throws -> DOM.TextPath {
        try #require(try parseText("<text><textPath \(attributes)>\(content)</textPath></text>")?.textPath)
    }

    @Test(arguments: [
        #"href='#p'"#,
        #"xlink:href='#p'"#,
    ])
    func hrefParses(attributes: String) throws {
        let textPath = try parseTextPath(attributes)
        #expect(textPath.href?.fragmentID == "p")
        #expect(textPath.path == nil)
        #expect(textPath.startOffset == nil)
        #expect(textPath.side == nil)
    }

    @Test
    func pathAttributeParses() throws {
        let textPath = try parseTextPath(#"path="M 0 0 L 10 0""#)
        #expect(textPath.href == nil)
        #expect(textPath.path?.segments.count == 2)
    }

    @Test(arguments: [
        ("10", DOM.TextPath.Offset.length(10)),
        ("2.5px", .length(2.5)),
        ("-4", .length(-4)),
        ("1in", .length(96)),
        ("50%", .percentage(50)),
        ("12.5%", .percentage(12.5)),
    ])
    func startOffsetParses(value: String, offset: DOM.TextPath.Offset) throws {
        let textPath = try parseTextPath(#"href='#p' startOffset="\#(value)""#)
        #expect(textPath.startOffset == offset)
    }

    @Test(arguments: ["abc", "5pxjunk", "20%junk", "5%%", "2cap", "1e80", "1e80%"])
    func invalidStartOffsetIsIgnored(_ value: String) throws {
        let textPath = try parseTextPath(#"href='#p' startOffset="\#(value)""#)
        #expect(textPath.startOffset == nil)
    }

    @Test(arguments: ["font-size='24'", "style='font-size: 2em'", "class='path'"])
    func pathUnitsUseTheComputedFontSizeAndRestoreTheParent(_ style: String) throws {
        let text = try #require(
            try parseText(
                """
                <style>.path { font-size: 24px }</style>
                <text font-size="12"><textPath href="#p" \(style) startOffset=" 2em " textLength="7ex">
                  <tspan dx="1em">A</tspan></textPath><tspan dx="1em">B</tspan></text>
                """
            )
        )
        let path = try #require(text.textPath)
        #expect(path.startOffset == .length(48))
        #expect(path.textLength == 84)
        guard case .span(let span)? = path.runs.last, case .span(let sibling)? = text.runs.last
        else {
            Issue.record("Missing text spans")
            return
        }
        #expect(span.dxList == [24])
        #expect(sibling.dxList == [12])
    }

    @Test
    func relativeStartOffsetDistinguishesExAndPathPercentages() throws {
        let ex = try parseTextPath("href='#p' font-size='24' startOffset='-3ex'")
        let percent = try parseTextPath("href='#p' font-size='24' startOffset=' 25% '")
        #expect(ex.startOffset == .length(-36))
        #expect(percent.startOffset == .percentage(25))
    }

    @Test(arguments: [
        ("left", DOM.TextPath.Side.left),
        ("right", .right),
    ])
    func sideParses(value: String, side: DOM.TextPath.Side) throws {
        #expect(try parseTextPath(#"href='#p' side="\#(value)""#).side == side)
    }

    @Test
    func presentationAttributesParse() throws {
        let textPath = try parseTextPath(#"id="tp" href='#p' fill="red" text-anchor="middle" style="font-size: 12px""#)
        #expect(textPath.id == "tp")
        #expect(textPath.attributes.fill == .color(.keyword(.red)))
        #expect(textPath.attributes.textAnchor == .middle)
        #expect(textPath.style.fontSize == 12)
    }

    @Test
    func textValueIsTheTextOfThePath() throws {
        let text = try #require(try parseText(#"<text x="5" y="6"><textPath href='#p'>on the path</textPath></text>"#))
        #expect(text.value == "on the path")
        #expect(text.textPath != nil)
    }

    @Test
    func keepsEveryPathAndItsStraightTextSiblings() throws {
        let text = try #require(
            try parseText(
                """
                <text>First<textPath href="#one">North</textPath><tspan>Mid</tspan>
                    <textPath>   </textPath><textPath href="#two">South</textPath>Last</text>
                """
            )
        )
        #expect(text.sections.map { DOM.TextRun.plainText(of: $0.runs) } == ["First", "North", "Mid", "South", "Last"])
        try #require(text.sections.count == 5)
        guard case .path(let north) = text.sections[1], case .path(let south) = text.sections[3] else {
            Issue.record("Expected two independent baselines")
            return
        }
        #expect(north.href?.fragmentID == "one")
        #expect(south.href?.fragmentID == "two")
    }

    @Test
    func pathBoundarySpaceKeepsItsOwnerWithoutChangingTheSectionLabel() throws {
        let text = try #require(
            try parseText(
                """
                <text><tspan font-size="12">A  </tspan>  <textPath href="#p">B</textPath>C  </text>
                """
            )
        )
        try #require(text.sections.count == 3)
        #expect(text.sections.map { DOM.TextRun.plainText(of: $0.runs) } == ["A", "B", "C"])
        guard case .span(let owner)? = text.sections[0].runs.first,
            case .spaceBeforePath(let following)? = owner.runs.last,
            case .path(let path) = text.sections[1]
        else {
            Issue.record("The separator should still be inside the smaller tspan")
            return
        }
        #expect(following === path)
        #expect(!DOM.TextRun.hasContent([.spaceBeforePath(path)]))
        #expect(text.sections[0].runs.count == 2)
        #expect(text.sections[2].runs.count == 1)
    }

    @Test
    func preservedAndDiscardedPathSeparatorsNeverEarnAnotherPosition() throws {
        let text = try #require(
            try parseText(
                """
                <text><tspan xml:space="preserve">A  </tspan>  <textPath href="#p">B</textPath>
                  <textPath>invalid</textPath><textPath href="#q">C</textPath></text>
                """
            )
        )
        #expect(text.sections.map { DOM.TextRun.plainText(of: $0.runs) } == ["A  ", "B", "C"])
        try #require(text.sections.first?.runs.count == 2)
        guard case .text("")? = text.sections.first?.runs.last else {
            Issue.record("The preserved spaces already separate the label from its path")
            return
        }
    }

    @Test
    func followingWordKeepsOneSeparatorAcrossThePathBoundary() throws {
        let text = try #require(
            try parseText(
                """
                <text><textPath href="#one">Start</textPath>
                    <tspan>   First</tspan>    <textPath href="#two">Middle</textPath><tspan>End</tspan></text>
                """
            )
        )
        let sections = text.sections.map { DOM.TextRun.plainText(of: $0.runs) }
        #expect(sections == ["Start", " First", "Middle", "End"])
    }

    @Test
    func pathSeparatorsStayOnTheCorrectSideOfDirectionMarks() throws {
        let text = try #require(
            try parseText(
                """
                <text>A &#x200F;<textPath href="#p" xml:space="preserve">B &#x200E;<tspan
                  display="none">C</tspan></textPath>  D</text>
                """
            )
        )
        try #require(text.sections.count == 3)
        let runs = text.sections[0].runs
        try #require(runs.count == 3)
        guard case .text("A") = runs[0], case .spaceBeforePath = runs[1], case .text("\u{200F}") = runs[2] else {
            Issue.record("The right-to-left mark must still follow the space")
            return
        }
        #expect(DOM.TextRun.plainText(of: text.sections[2].runs) == "D")
    }

    @Test
    func whitespaceBetweenPathsDoesNotCreateASeparateVisibleRun() throws {
        let text = try #require(
            try parseText(
                """
                <text>
                    <textPath href="#one">North</textPath>
                    <textPath href="#two">South</textPath>
                </text>
                """
            )
        )
        #expect(text.sections.map { DOM.TextRun.plainText(of: $0.runs) } == ["North", "South"])
    }

    @Test
    func preservedSpacesAndSubsequentCollapsedTextShareAWhitespaceBoundary() throws {
        let text = try #require(
            try parseText(
                """
                <text><textPath href="#one" xml:space="preserve">A  </textPath>   B
                    <textPath href="#two">C</textPath><tspan xml:space="preserve">  D  </tspan>   </text>
                """
            )
        )
        let sections = text.sections.map { DOM.TextRun.plainText(of: $0.runs) }
        #expect(sections == ["A  ", "B", "C", "  D  "])
    }

    @Test(
        arguments: [
            ("After", "After"),
            (" After", " After"),
            ("\t\tAfter", " After"),
            ("<tspan> After</tspan>", " After"),
            ("  <tspan>  After  </tspan>  ", " After"),
            ("\u{00A0}After", "\u{00A0}After"),
        ] as [(String, String)]
    )
    func inlineWhitespaceAfterAPathCollapsesOnce(_ content: String, _ expected: String) throws {
        let text = try #require(try parseText("<text><textPath href='#p'>Start</textPath>\(content)</text>"))
        #expect(text.sections.map { DOM.TextRun.plainText(of: $0.runs) } == ["Start", expected])
    }

    @Test
    func invalidPathDoesNotSplitTheSurroundingInlineText() throws {
        let text = try #require(try parseText("<text>Some <textPath>bad</textPath> text</text>"))
        #expect(text.value == "Some text")
        #expect(text.sections.count == 1)
    }

    @Test
    func pathOwnsItsFittingParameters() throws {
        let path = try parseTextPath(#"href='#p' textLength="82" lengthAdjust="spacingAndGlyphs""#)
        #expect(path.textLength == 82)
        #expect(path.lengthAdjust == .spacingAndGlyphs)
    }

    @Test
    func emptyTextPathIsNotParsed() throws {
        #expect(try parseText(#"<text><textPath href='#p'>  </textPath></text>"#) == nil)
    }

    @Test
    func tspansKeepTheirOrderAndAttributes() throws {
        let textPath = try parseTextPath(
            #"href='#p'"#,
            #"one <tspan fill="red">two <tspan font-weight="bold">three</tspan></tspan> four"#
        )

        #expect(DOM.TextRun.plainText(of: textPath.runs) == "one two three four")
        #expect(textPath.runs.count == 3)
        guard textPath.runs.count == 3,
            case .text(let first) = textPath.runs[0],
            case .span(let span) = textPath.runs[1],
            case .text(let last) = textPath.runs[2]
        else {
            Issue.record("unexpected runs")
            return
        }
        #expect(first == "one ")
        #expect(last == " four")
        #expect(span.attributes.fill == .color(.keyword(.red)))
        guard span.runs.count == 2, case .span(let inner) = span.runs[1] else {
            Issue.record("missing nested tspan")
            return
        }
        #expect(inner.attributes.fontWeight == .bold)
        #expect(DOM.TextRun.plainText(of: inner.runs) == "three")
    }

    @Test(arguments: [
        ("  hello  ", "hello"),
        ("\n    hello\n    world\n  ", "hello world"),
        ("a\t\tb", "a b"),
        ("a <tspan> b </tspan> c", "a b c"),
        ("a<tspan> </tspan>b", "a b"),
        ("a <tspan>b </tspan>", "a b"),
    ])
    func whitespaceCollapses(content: String, expected: String) throws {
        let textPath = try parseTextPath(#"href='#p'"#, content)
        #expect(DOM.TextRun.plainText(of: textPath.runs) == expected)
    }

    @Test
    func saxParserKeepsTextAndElementsInOrder() throws {
        let root = try XML.SAXParser.parse(data: Data("<a>one<b>two</b>three</a>".utf8))
        let nodes = root.nodes.map { node -> String in
            switch node {
            case .text(let text): return text
            case .element(let element): return "<\(element.name)>"
            }
        }
        #expect(nodes == ["one", "<b>", "three"])
        #expect(root.innerText == "onethree")
        #expect(root.children.map(\.name) == ["b"])
    }
}
