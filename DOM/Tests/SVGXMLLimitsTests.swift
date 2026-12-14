// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
import Testing

struct SVGXMLLimitsTests {
    private func parse(_ xml: String, limits: SVGResourceLimits = .untrusted) throws -> XML.Element {
        try SVGResourceBudget.run(configuration: limits) {
            try XML.SAXParser.parse(data: Data(xml.utf8))
        }
    }

    @Test
    func allowsExportedDoctypeAndPredefinedEntities() throws {
        let xml = """
            <?xml version="1.0"?>
            <!-- <!DOCTYPE example [ ]> -->
            <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN"
             "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
            <svg><text>A &amp; B &#x2014; <![CDATA[<tag>]]> done</text></svg>
            """
        let root = try parse(xml)
        #expect(root.children.first?.innerText == "A & B — <tag> done")
        #expect(root.children.first?.nodes.count == 1)
    }

    @Test(arguments: [String.Encoding.utf8, .utf16, .utf16BigEndian, .utf16LittleEndian, .utf32])
    func refusesInternalSubsetsBeforeEntityResolution(encoding: String.Encoding) throws {
        let xml = """
            <?xml version="1.0"?><?label value="ignored"?>
            <!-- comment -->
            <!DOCTYPE svg [<!ENTITY label "sample">]>
            <svg><text>&label;</text></svg>
            """
        let bytes = try #require(xml.data(using: encoding))
        #expect(throws: DOMXMLParser.Error.self) {
            _ = try XML.SAXParser.parse(data: bytes)
        }
    }

    @Test
    func acceptsUTF16() throws {
        let xml = try #require("<svg><text>東京</text></svg>".data(using: .utf16))
        let root = try XML.SAXParser.parse(data: xml)
        #expect(root.children.first?.innerText == "東京")
    }

    @Test(arguments: ["whitespace", "comment", "instruction", "doctype"])
    func chargesLongPrologSections(_ kind: String) throws {
        let spaces = String(repeating: " ", count: 16_384)
        let prefix =
            switch kind {
            case "comment": "<!--\(spaces)-->"
            case "instruction": "<?layout \(spaces)?>"
            case "doctype": "<!DOCTYPE svg\(spaces)>"
            default: spaces
            }
        let source = prefix + "<svg/>"
        #expect(try parse(source).name == "svg")
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 2
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 2)) {
            _ = try parse(source, limits: limits)
        }
    }

    @Test(arguments: ["<!--unfinished", "<?unfinished", "<!DOCTYPE svg SYSTEM 'unfinished", "<!"])
    func rejectsIncompletePrologs(_ prefix: String) {
        #expect(throws: DOMXMLParser.Error.self) { _ = try parse(prefix + "<svg/>") }
    }

    @Test
    func inputBytesAreChargedBeforeDecoding() throws {
        let source = "<svg/>"
        var limits = SVGResourceLimits.untrusted
        limits.maxInputBytes = source.utf8.count
        _ = try parse(source, limits: limits)
        #expect(throws: SVGResourceLimitError(resource: .inputBytes, limit: source.utf8.count)) {
            _ = try parse(source + "\n", limits: limits)
        }
    }

    @Test
    func countsAttributesAndDecodedCharacterDataAsUTF8() throws {
        let source = #"<svg x="7"><text>é&amp;<![CDATA[猫]]></text></svg>"#
        var limits = SVGResourceLimits.untrusted
        limits.maxXMLBytes = "svgx7texté&猫".utf8.count
        _ = try parse(source, limits: limits)
        limits.maxXMLBytes -= 1
        #expect(throws: SVGResourceLimitError(resource: .xmlBytes, limit: limits.maxXMLBytes)) {
            _ = try parse(source, limits: limits)
        }
    }

    @Test
    func accountsForSkippedForeignNodes() {
        let source = #"<svg><g xmlns="urn:foreign"><h/></g></svg>"#
        var limits = SVGResourceLimits.untrusted
        limits.maxElements = 2
        #expect(throws: SVGResourceLimitError(resource: .elements, limit: 2)) {
            _ = try parse(source, limits: limits)
        }
        limits.maxElements = 3
        limits.maxDepth = 2
        #expect(throws: SVGResourceLimitError(resource: .depth, limit: 2)) {
            _ = try parse(source, limits: limits)
        }
    }

    @Test
    func recursiveDepthIsIndependentOfGroupDepth() throws {
        var limits = SVGResourceLimits.untrusted
        limits.maxRecursiveDepth = 2
        _ = try parse("<svg><g><g><svg/></g></g><svg/></svg>", limits: limits)
        #expect(throws: SVGResourceLimitError(resource: .recursiveDepth, limit: 2)) {
            _ = try parse("<svg><text><tspan><tspan/></tspan></text></svg>", limits: limits)
        }
    }
}
