// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct ParserXMLAnimationTests {

    private func rect(_ animation: String, base: String = #"width="10""#) throws -> DOM.Rect {
        let svg = try DOM.SVG.parse(
            data: Data(
                #"<svg width="99" height="99"><rect \#(base) height="9" fill="red">\#(animation)</rect></svg>"#.utf8
            )
        )
        return try #require(svg.childElements.first as? DOM.Rect)
    }

    @Test(arguments: [
        #"<animate attributeName="width" from="0" to="50" dur="1s" fill="freeze"/>"#,
        #"<animate attributeName="width" values="0; 70 ;50;" dur="200ms" begin="0.3s" fill="freeze" repeatCount="3"/>"#,
        #"<animate attributeName="width" to="50" dur="0:02" begin="click; a.end+1s" fill="freeze"/>"#,
        #"<set attributeName="width" to="50" begin="1s"/>"#,
        #"<set attributeName="width" to="50" dur="1s" fill="freeze"/>"#,
    ])
    func anAnimationThatEndsLeavesItsLastValue(_ animation: String) throws {
        #expect(try rect(animation).width == 50)
    }

    @Test(arguments: [
        #"<animate attributeName="width" from="0" to="50" dur="1s"/>"#,
        #"<animate attributeName="width" from="0" to="50" fill="freeze"/>"#,
        #"<animate attributeName="width" from="0" to="50" dur="1s" repeatCount="indefinite" fill="freeze"/>"#,
        #"<animate attributeName="width" from="0" to="50" dur="1s" repeatCount="1.5" fill="freeze"/>"#,
        #"<animate attributeName="width" from="0" to="50" dur="1s" repeatDur="indefinite"/>"#,
        #"<animate attributeName="width" to="50" dur="1s" begin="click" fill="freeze"/>"#,
        #"<animate attributeName="width" to="50" dur="1s" end="2s" fill="freeze"/>"#,
        #"<animate attributeName="width" to="50" dur="1s" additive="sum" fill="freeze"/>"#,
        #"<animate attributeName="width" by="50" dur="1s" fill="freeze"/>"#,
        ##"<animate attributeName="width" to="50" dur="1s" fill="freeze" href="#other"/>"##,
        #"<set attributeName="width" to="50" begin="mouseover"/>"#,
        #"<set attributeName="width" to="50" dur="1s"/>"#,
        #"<animate to="50" dur="1s" fill="freeze"/>"#,
    ])
    func anyOtherAnimationLeavesTheAuthoredValue(_ animation: String) throws {
        #expect(try rect(animation).width == 10)
    }

    @Test
    func anEndlessAnimationSuppliesAMissingValue() throws {
        let endless = #"<animate attributeName="width" values="30;50" dur="1s" repeatCount="indefinite"/>"#
        #expect(try rect(endless, base: "").width == 30)
        #expect(try rect(endless, base: #"width="""#).width == 30)
        let radius = endless.replacing("width", with: "rx")
        #expect(try rect(radius).rx == 30)
        // this one has not begun
        #expect(try rect(radius.replacing("dur=", with: #"begin="other.end" dur="#)).rx == nil)
    }

    @Test
    func aPresentationAttributeOverridesTheStyle() throws {
        let animation = #"<animate attributeName="fill" from="red" to="blue" dur="1s" fill="freeze"/>"#
        func fill(_ base: String) throws -> DOM.Fill? {
            DOM.presentationAttributes(for: try rect(animation, base: #"width="10" \#(base)"#), styles: []).fill
        }
        #expect(try fill("") == .color(.keyword(.blue)))
        #expect(try fill(#"style="fill: lime""#) == .color(.keyword(.blue)))
        #expect(try fill(#"style="fill: lime !important""#) == .color(.keyword(.lime)))
    }

    @Test
    func transforms() throws {
        func transform(_ attributes: String) throws -> [DOM.Transform]? {
            let animation = #"<animateTransform attributeName="transform" dur="1s" fill="freeze" \#(attributes)/>"#
            return try rect(animation, base: #"width="10" transform="translate(5)""#).attributes.transform
        }
        #expect(try transform(#"type="rotate" from="0 3 4" to="90 3 4""#) == [.rotatePoint(angle: 90, cx: 3, cy: 4)])
        #expect(try transform(#"values="0 0;8 9""#) == [.translate(tx: 8, ty: 9)])
        #expect(
            try transform(#"type="scale" from="0" to="2" additive="sum""#)
                == [.translate(tx: 5, ty: 0), .scale(sx: 2, sy: 2)]
        )
    }

    // looking through all the children of `defs` for each definition took far longer than a minute on a debug build
    @Test(.timeLimit(.minutes(1)))
    func manyDefinitionsInOneElementAreLookedOverOnce() throws {
        let animation = #"<animate attributeName="x2" from="0" to="1" dur="1s" fill="freeze"/>"#
        let gradients = (0..<15_000).map {
            #"<linearGradient id="g\#($0)" x2="0.5"><stop offset="0" stop-color="red"/></linearGradient>"#
        }
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
                <defs>\(gradients.joined())<linearGradient id="last">\(animation)</linearGradient></defs>
                <rect width="10" height="10" fill="url(#g14999)"/>
                </svg>
                """
        )
        #expect(svg.defs.linearGradients.count == 15_001)
        #expect(svg.defs.linearGradients.first?.x2 == 0.5)
        #expect(svg.defs.linearGradients.last?.x2 == 1)
    }
}
