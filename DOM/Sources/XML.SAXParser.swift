//
//  XML.SAXParser.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 28/1/17.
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

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

package extension XML {

    final class SAXParser: NSObject, XMLParserDelegate {

        #if canImport(FoundationXML)
        package typealias FoundationXMLParser = FoundationXML.XMLParser
        #else
        package typealias FoundationXMLParser = Foundation.XMLParser
        #endif

        private let parser: FoundationXMLParser
        private let validNamespaces = Set(["http://www.w3.org/2000/svg", ""])

        private var rootNode: Element?
        /// Nesting depth inside an element from a foreign namespace (`<inkscape:foo>`); its whole subtree is dropped.
        private var foreignDepth = 0
        private var elements: [Element]
        private var label: LabelInput?

        private final class LabelInput {
            let root: Element
            let startDepth: Int
            var remainingElements = 1024
            var remainingBytes = 65536

            init(root: Element, depth: Int) {
                self.root = root
                self.startDepth = depth
                root.labelChildren = []
            }

            func acceptsChild(namespaceURI: String?, depth: Int, attributes: [String: String]) -> Bool {
                guard root.labelError == nil else { return false }
                guard namespaceURI == DOM.ForeignObject.xhtml else {
                    root.labelError = "non-XHTML child"
                    return false
                }
                guard depth - startDepth < 32, remainingElements > 0 else {
                    root.labelError = "label exceeds the nesting or element limit"
                    return false
                }
                remainingElements -= 1
                for (key, value) in attributes where !accepts(key) || !accepts(value) {
                    return false
                }
                return true
            }

            func accepts(_ text: String) -> Bool {
                guard root.labelError == nil else { return false }
                remainingBytes -= text.utf8.count
                guard remainingBytes >= 0 else {
                    root.labelError = "label exceeds the text and attributes limit"
                    return false
                }
                return true
            }
        }

        // SwiftDraw fork change. Count XML before namespace filtering and before creating DOM nodes.
        private var nesting = 0
        private var recursiveDepth = 0
        private var textDepth = 0
        private let recursiveElements: Set<String> = ["svg", "symbol", "switch", "tspan", "textPath"]
        private var aborted = false

        private init(data: Data) {
            self.parser = FoundationXMLParser(data: data)
            self.elements = [Element]()
            super.init()

            parser.delegate = self
            parser.shouldProcessNamespaces = true
            parser.shouldResolveExternalEntities = false
            parser.externalEntityResolvingPolicy = .never
        }

        package static func parse(data: Data) throws -> Element {
            guard let data = try XML.xmlBytes(data).flatMap(Prolog.document) else {
                try SVGResourceBudget.check()
                throw XMLParser.Error.invalidDocument(error: nil, element: nil, line: 1, column: 1)
            }
            let parser = SAXParser(data: data)

            guard
                parser.parser.parse(),
                !parser.aborted, parser.nesting == 0, parser.elements.isEmpty,
                let rootNode = parser.rootNode
            else {
                try SVGResourceBudget.check()
                throw XMLParser.Error.invalidDocument(
                    error: parser.parser.parserError,
                    element: parser.elements.last?.name,
                    line: parser.parser.lineNumber,
                    column: parser.parser.columnNumber
                )
            }

            return rootNode
        }

        package static func parse(contentsOf url: URL) throws -> Element {
            // SwiftDraw fork change. Code and symbol generators share the bounded local reader.
            let data = try SVGLocalFile.contents(of: url)
            return try parse(data: data)
        }

        package func isValidNamespaceURI(_ uri: String?) -> Bool {
            validNamespaces.contains(uri ?? "")
        }

        private func abort() {
            guard !aborted else { return }
            aborted = true
            parser.abortParsing()
        }

        package func parser(
            _ parser: FoundationXMLParser,
            foundInternalEntityDeclarationWithName name: String,
            value: String?
        ) {
            abort()
        }

        package func parser(
            _ parser: FoundationXMLParser,
            foundExternalEntityDeclarationWithName name: String,
            publicID: String?,
            systemID: String?
        ) {
            abort()
        }

        package func parser(
            _ parser: FoundationXMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName _: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            guard self.parser === parser, !aborted else { return }
            nesting += 1
            if elementName == "text" { textDepth += 1 }
            // Links are ordinary iterative containers except when nested inside a text run.
            if recursiveElements.contains(elementName) || (elementName == "a" && textDepth > 0) {
                recursiveDepth += 1
            }
            let size = attributeDict.reduce(elementName.utf8.count) { $0 + $1.key.utf8.count + $1.value.utf8.count }
            guard SVGResourceBudget.consume(.elements, 1),
                SVGResourceBudget.consume(.xmlBytes, size),
                SVGResourceBudget.spend(1 + attributeDict.count),
                SVGResourceBudget.allows(.depth, nesting), nesting <= 512,
                SVGResourceBudget.allows(.recursiveDepth, recursiveDepth), recursiveDepth <= 16
            else { return abort() }
            guard foreignDepth == 0 else {
                foreignDepth += 1
                return
            }

            if let label {
                guard label.acceptsChild(namespaceURI: namespaceURI, depth: elements.count, attributes: attributeDict)
                else {
                    foreignDepth = 1
                    return
                }
                guard let parent = elements.last else { return abort() }
                let child = Element(name: elementName, attributes: attributeDict)
                child.labelChildren = []
                parent.labelChildren?.append(child)
                parent.nodes.append(.element(child))
                elements.append(child)
                return
            }
            guard isValidNamespaceURI(namespaceURI) else {
                foreignDepth = 1
                return
            }

            let element = Element(name: elementName, attributes: attributeDict)
            element.parsedLocation = (line: parser.lineNumber, column: parser.columnNumber)

            elements.last?.appendChild(element)
            elements.append(element)

            if rootNode == nil {
                rootNode = element
            }
            if elementName == "foreignObject" {
                rootNode?.containsLabels = true
                label = LabelInput(root: element, depth: elements.count)
            }
        }

        package func parser(
            _ parser: FoundationXMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName _: String?
        ) {
            guard !aborted else { return }
            nesting -= 1
            if elementName == "text" { textDepth -= 1 }
            if recursiveElements.contains(elementName) || (elementName == "a" && textDepth > 0) {
                recursiveDepth -= 1
            }
            if foreignDepth > 0 {
                foreignDepth -= 1
                return
            }
            guard elements.last?.name == elementName else {
                return abort()
            }

            if elements.last === label?.root { label = nil }
            elements.removeLast()
        }

        package func parser(_ parser: FoundationXMLParser, foundCharacters string: String) {
            guard SVGResourceBudget.consume(.xmlBytes, string.utf8.count), SVGResourceBudget.spend() else {
                return abort()
            }
            guard foreignDepth == 0, let element = elements.last else { return }
            if let label, !label.accepts(string) { return }
            element.appendText(string)
        }

        package func parser(_ parser: FoundationXMLParser, foundCDATA CDATABlock: Data) {
            guard let text = String(data: CDATABlock, encoding: .utf8) else { return abort() }
            self.parser(parser, foundCharacters: text)
        }
    }
}
