//
//  XML.swift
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

package enum XML { /* namespace */  }

package extension XML {
    final class Element {

        package let name: String
        package var attributes: [String: String]
        package var children = [Element]()
        package var innerText: String?
        /// The child elements and the text between them, in document order
        package var nodes = [Node]()

        // XHTML is visible to CSS selectors and the label parser only. It never contributes SVG
        // graphics, IDs, stylesheets, fonts, or references to the surrounding document.
        var labelChildren: [Element]?
        var selectorChildren: [Element] { labelChildren ?? children }
        var labelError: String?
        var containsLabels = false

        /// The `animate`, `animateTransform` and `set` elements among the children. Every definition asks
        /// the elements around it for their attributes, and one element can hold thousands of definitions,
        /// so its children are looked over once. Read it only when the element is complete.
        private(set) lazy var animations = children.filter {
            $0.name == "animate" || $0.name == "animateTransform" || $0.name == "set"
        }

        package var parsedLocation: (line: Int, column: Int)?

        package init(name: String, attributes: [String: String] = [:]) {
            self.name = name
            self.attributes = attributes
            self.innerText = nil
        }

        // SwiftDraw fork change. ARC would otherwise release both child arrays recursively
        // at the end of a parse, including on failure inside a deeply embedded image.
        // Leave independently retained subtrees intact for their other owners.
        deinit {
            guard !children.isEmpty else { return }
            nodes = []
            var pending = children
            children = []
            while !pending.isEmpty {
                var child = pending.removeLast()
                guard isKnownUniquelyReferenced(&child), !child.children.isEmpty else { continue }
                child.nodes = []
                pending.append(contentsOf: child.children)
                child.children = []
            }
        }

        package enum Node {
            case text(String)
            case element(Element)
        }

        /// Appends character data to `innerText` and to the last text node.
        package func appendText(_ string: String) {
            // SwiftDraw fork change. XML parsers may fragment text into many small callbacks.
            if innerText == nil {
                innerText = string
            } else {
                innerText?.append(string)
            }
            if case .text? = nodes.last, case .text(var text) = nodes.removeLast() {
                text.append(string)
                nodes.append(.text(text))
            } else {
                nodes.append(.text(string))
            }
        }

        /// Appends a child element to `children` and to `nodes`.
        package func appendChild(_ element: Element) {
            children.append(element)
            nodes.append(.element(element))
        }
    }
}
