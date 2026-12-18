// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

struct XMLEntitiesTests {
    private func parse(
        _ declarations: String,
        _ body: String,
        limits: SVGResourceLimits = .untrusted
    ) throws -> XML.Element {
        try SVGResourceBudget.run(configuration: limits) {
            try XML.SAXParser.parse(data: Data("<!DOCTYPE svg [\(declarations)]>\(body)".utf8))
        }
    }

    @Test
    func illustratorNamespacesAndStyles() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <?xml version="1.0" encoding="utf-8"?>
                <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd" [
                    <!ENTITY ns_svg "http://www.w3.org/2000/svg">
                    <!ENTITY ns_xlink "http://www.w3.org/1999/xlink">
                    <!ENTITY st0 "fill:#CC3333;stroke-width:4;">
                ]>
                <svg xmlns="&ns_svg;" xmlns:xlink="&ns_xlink;" width="20" height="10">
                    <rect id="a" width="5" height="5" style="&st0;"/><use xlink:href="#a" x="10"/>
                </svg>
                """
        )
        #expect(svg.childElements.count == 2)
        #expect(svg.childElements.first?.style.strokeWidth == 4)
        #expect(svg.childElements.last is DOM.Use)
    }

    @Test(arguments: [String.Encoding.utf8, .utf16, .utf16BigEndian, .utf16LittleEndian])
    func expandsInEveryEncoding(_ encoding: String.Encoding) throws {
        let xml = """
            <?label value="ignored"?><!-- comment [ -->
            <!DOCTYPE svg [<!ENTITY label "名前">]>
            <svg><text>&label; é</text></svg>
            """
        let root = try XML.SAXParser.parse(data: #require(xml.data(using: encoding)))
        #expect(root.children.first?.innerText == "名前 é")
    }

    @Test(
        arguments: [
            // references in an entity, in either order of declaration
            (#"<!ENTITY a "&b; 1"><!ENTITY b "2">"#, "&a;", "2 1"),
            // the first declaration counts
            (#"<!ENTITY a "1"><!ENTITY a "2">"#, "&a;", "1"),
            // a quotation mark, and an ampersand that is read again
            (#"<!ENTITY a '"&#38;lt;&#x26;#233;"'>"#, "&a;", "\"<é\""),
            (#"<!ENTITY a "x"><!ENTITY amp "no">"#, "&amp;a;&#38;a;<![CDATA[&a;]]>", "&a;&a;&a;"),
            // other declarations, instructions and comments
            (#"<!-- don't --><!ELEMENT svg ANY><?x ]?><!NOTATION n SYSTEM "]>">%p; <!ENTITY a "1">"#, "&a;", "1"),
            (#"<!ENTITY % p "x"><!ENTITY out SYSTEM "file:///etc/hosts"><!ENTITY a "1">"#, "&a;", "1"),
        ]
    )
    func replacesReferences(declarations: String, text: String, expected: String) throws {
        let root = try parse(declarations, "<svg><text>\(text)</text></svg>")
        #expect(root.children.first?.innerText == expected)
    }

    @Test
    func quotationMarkDoesNotEndAnAttribute() throws {
        let declarations = #"<!ENTITY q 'a"b'><!ENTITY s "c'd">"#
        let root = try parse(declarations, #"<svg x="&q;&s;" y='&q;&s;'><!-- &q; --></svg>"#)
        #expect(root.attributes == ["x": #"a"bc'd"#, "y": #"a"bc'd"#])
    }

    @Test
    func entityCanContainElements() throws {
        let declarations = #"<!ENTITY id "z"><!ENTITY shape '<rect id="&id;"/><g><path/></g>'>"#
        let root = try parse(declarations, "<svg>&shape;</svg>")
        #expect(root.children.map(\.name) == ["rect", "g"])
        #expect(root.children.first?.attributes == ["id": "z"])
    }

    @Test
    func attributeListSuppliesANamespace() throws {
        let declarations = #"<!ATTLIST svg xmlns:xlink CDATA #FIXED "http://www.w3.org/1999/xlink">"#
        let svg = try DOM.SVG.parse(
            xml: """
                <!DOCTYPE svg [ \(declarations) ]>
                <svg width="9" height="9"><rect id="a" width="1" height="1"/><use xlink:href="#a"/></svg>
                """
        )
        #expect(svg.childElements.last is DOM.Use)
    }

    @Test
    func linesKeepTheirNumbers() throws {
        let root = try parse("\n<!ENTITY a\n \"1\">\n\n", "\n<svg>\n<g/></svg>")
        #expect(root.parsedLocation?.line == 6)
        #expect(root.children.first?.parsedLocation?.line == 7)
    }

    @Test(
        arguments: [
            ("", "&missing;"),
            // never read from a file or the network
            (#"<!ENTITY a SYSTEM "file:///etc/hosts">"#, "&a;"),
            (#"<!ENTITY a PUBLIC "x" "http://localhost/a">"#, "&a;"),
            (#"<!ENTITY a "&a;">"#, "&a;"),
            (#"<!ENTITY a "&b;"><!ENTITY b "&a;">"#, "&a;"),
            (#"<!ENTITY a "<g>">"#, "&a;"),
            ("<!ENTITY a \"1\"", "&a;"),
            ("oops", ""),
        ]
    )
    func rejects(declarations: String, text: String) {
        #expect(throws: DOMXMLParser.Error.self) { try parse(declarations, "<svg>\(text)</svg>") }
    }

    // Ten levels of ten references would come to ten billion characters, or to as many empty strings.
    @Test(.timeLimit(.minutes(1)), arguments: ["lol", ""])
    func nestedEntitiesStopAtTheTextLimit(_ text: String) {
        let levels = (1...10).map { level in
            "<!ENTITY e\(level) \"\(String(repeating: "&e\(level - 1);", count: 10))\">"
        }
        var limits = SVGResourceLimits.untrusted
        limits.maxXMLBytes = 500_000
        #expect(throws: SVGResourceLimitError(resource: .xmlBytes, limit: 500_000)) {
            try parse("<!ENTITY e0 \"\(text)\">" + levels.joined(), "<svg>&e10;</svg>", limits: limits)
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["&", "&#", "&a", "<!--", "%", "<![CDATA["])
    func unfinishedMarksAreReadOnce(_ mark: String) {
        let marks = String(repeating: mark, count: 100_000)
        _ = try? parse("<!ENTITY a \"1\">", "<svg>\(marks)</svg>")
        _ = try? parse("<!ENTITY a \"\(marks)\">", "<svg>&a;</svg>")
        _ = try? parse(marks, "<svg/>")
    }
}
