// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct ParserXMLWhiteSpaceTests {

    /// The characters of the first `<text>` of a document with these elements
    private func text(_ body: String) throws -> String {
        let xml = #"<svg xmlns="http://www.w3.org/2000/svg" width="9" height="9">\#(body)</svg>"#
        let svg = try DOM.SVG.parse(data: Data(xml.utf8))
        var pending = svg.childElements
        while let element = pending.popLast() {
            if let text = element as? DOM.Text { return DOM.TextRun.plainText(of: text.runs) }
            if let group = element as? any ContainerElement { pending += group.childElements }
        }
        throw CocoaError(.formatting)
    }

    @Test(arguments: [
        // svglite, svgbob and other diagram generators use a style sheet
        "<style>text { white-space: pre }</style><text> a  b </text>",
        "<style>.t { white-space: PRE-WRAP }</style><text class=\"t\"> a  b </text>",
        "<text style=\"white-space: break-spaces\"> a  b </text>",
        "<text white-space=\"pre\"> a  b </text>",
        "<text xml:space=\"preserve\"> a  b </text>",
        // spans inherit it
        "<style>text { white-space: pre }</style><text><tspan> a  b </tspan></text>",
        "<text xml:space=\"preserve\"><tspan> a  b </tspan></text>",
        // the property replaces the attribute
        "<style>text { white-space: pre }</style><text xml:space=\"default\"> a  b </text>",
    ])
    func preserves(_ body: String) throws {
        #expect(try text(body) == " a  b ")
    }

    @Test(arguments: [
        "<text> a  b </text>",
        "<style>text { white-space: normal }</style><text xml:space=\"preserve\"> a  b </text>",
        "<style>.t { white-space: pre } text.t { white-space: initial }</style><text class=\"t\"> a  b </text>",
        "<text style=\"white-space: pre; white-space: nowrap\"> a  b </text>",
        // text inherits neither from what is around it
        "<g xml:space=\"preserve\"><text> a  b </text></g>",
        "<g style=\"white-space: pre\"><g><text> a  b </text></g></g>",
        "<style>svg { white-space: pre }</style><text> a  b </text>",
    ])
    func collapses(_ body: String) throws {
        #expect(try text(body) == "a b")
    }

    @Test
    func spanChangesItsOwnCharacters() throws {
        let body = #"<style>.p { white-space: pre }</style><text> a <tspan class="p">  b  </tspan> c  d</text>"#
        #expect(try text(body) == "a   b  c d")
    }
}
