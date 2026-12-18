// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreText)
import Foundation
import Testing

/// Text styles beside a plain way of writing the same label
struct TextStyleDrawingTests {

    private func label(_ attributes: String, _ content: String, style: String = "") throws -> DrawnPicture {
        try DrawnPicture(
            "\(style)<text x='5' y='40' font-family='Helvetica' font-size='20' \(attributes)>\(content)</text>",
            attributes: #"width="200" height="60""#
        )
    }

    @Test(arguments: [
        ("uppercase", "straße 1a", "STRASSE 1A"),
        ("lowercase", "ÉTÉ Two", "été two"),
        ("capitalize", "don't re-run 2nd «été»", "Don't Re-Run 2nd «Été»"),
        ("none", "As Is", "As Is"),
        ("sideways", "As Is", "As Is"),
    ])
    func textTransform(_ value: String, _ authored: String, _ drawn: String) throws {
        let plain = try label("", drawn)
        #expect(!plain.isEmpty)
        #expect(try label("style='text-transform: \(value)'", authored) == plain)
        #expect(try label("class='a'", authored, style: "<style>.a { text-transform: \(value) }</style>") == plain)
    }

    @Test
    func textTransformIsInheritedAndOverridden() throws {
        let nested = try DrawnPicture(
            """
            <g style="text-transform: uppercase" font-size="20"><text x="5" y="40">a<tspan>b</tspan><tspan
            style="text-transform: none">c</tspan></text></g>
            """
        )
        let plain = #"<text x="5" y="40" font-size="20">A<tspan>B</tspan><tspan>c</tspan></text>"#
        #expect(try nested == DrawnPicture(plain))
    }

    @Test
    func capitalizeSeesWordsThatSpansDivide() throws {
        let divided = try label("style='text-transform: capitalize'", "on<tspan>e</tspan> <tspan>t</tspan>wo")
        #expect(try divided == label("", "On<tspan>e</tspan> <tspan>T</tspan>wo"))
    }

    @Test
    func textTransformIsNotAPresentationAttribute() throws {
        #expect(try label("text-transform='uppercase'", "a") == label("", "a"))
    }

    @Test(arguments: [
        "underline red", "underline dotted rgb(255 0 0 / 50%)", "wavy underline 2px",
        "currentColor underline from-font",
    ])
    func decorationShorthand(_ value: String) throws {
        let plain = try label("text-decoration='underline'", "line")
        #expect(try plain != label("", "line"))
        #expect(try label("style='text-decoration: \(value)'", "line") == plain)
        #expect(try label("text-decoration='\(value)'", "line") == plain)
    }

    @Test(arguments: ["underline nonsense", "underline underline", "red"])
    func decorationsWithoutALine(_ value: String) throws {
        #expect(try label("style='text-decoration: \(value)'", "line") == label("", "line"))
    }

    @Test(arguments: [
        ("<tspan opacity='.5'>b</tspan>", "<tspan fill-opacity='.5'>b</tspan>"),
        (
            "<tspan opacity='.5'>b<tspan opacity='.5'>c</tspan>d</tspan>",
            "<tspan fill-opacity='.5'>b<tspan fill-opacity='.25'>c</tspan>d</tspan>"
        ),
        (
            "<tspan fill-opacity='.5' opacity='.5'>b<tspan>c</tspan></tspan>",
            "<tspan fill-opacity='.25'>b<tspan>c</tspan></tspan>"
        ),
        (
            "<tspan style='opacity: 50%' text-decoration='underline'>b</tspan>",
            "<tspan fill-opacity='.5' text-decoration='underline'>b</tspan>"
        ),
    ])
    func opacityOfASpan(_ content: String, _ plain: String) throws {
        let drawn = try label("", "a\(content)e")
        #expect(try drawn == label("", "a\(plain)e"))
        #expect(try drawn != label("", "abcde"))
    }

    @Test
    func opacityOfATextPath() throws {
        let path = #"<path id="p" d="M5 40h90"/>"#
        let drawn = try DrawnPicture(
            ##"\##(path)<text font-size="20"><textPath href="#p" opacity=".5">abc</textPath></text>"##
        )
        let plain = try DrawnPicture(
            ##"\##(path)<text font-size="20"><textPath href="#p" fill-opacity=".5">abc</textPath></text>"##
        )
        #expect(!plain.isEmpty)
        #expect(drawn == plain)
    }
}
#endif
