//
//  DOM.Element.swift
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

import Foundation

package protocol ContainerElement {
    var childElements: [DOM.GraphicsElement] { get set }
}

package protocol ElementAttributes {
    var id: String? { get set }
    var `class`: String? { get set }
}

package extension DOM {

    class Element {}

    class GraphicsElement: Element, ElementAttributes {
        package var id: String?
        package var `class`: String?

        package var attributes = PresentationAttributes()
        package var style = PresentationAttributes()
        // stylesheet declarations matched at parse time; nil for elements built in code
        package var matchedStyle: StyleSheet.Matched?
        // style="" declarations marked !important
        package var importantStyle = PresentationAttributes()

        // SwiftDraw fork change. Authored length belongs to the geometry and is never inherited.
        package var pathLength: Float?

        // SVG 2 §5.8 conditional processing attributes, nil when absent
        package var systemLanguage: String?
        package var requiredExtensions: String?
    }

    final class Line: GraphicsElement {
        package var x1: Coordinate
        package var y1: Coordinate
        package var x2: Coordinate
        package var y2: Coordinate

        package init(x1: Coordinate, y1: Coordinate, x2: Coordinate, y2: Coordinate) {
            self.x1 = x1
            self.y1 = y1
            self.x2 = x2
            self.y2 = y2
            super.init()
        }
    }

    final class Circle: GraphicsElement {
        package var cx: Coordinate?
        package var cy: Coordinate?
        package var r: Coordinate

        package init(cx: Coordinate?, cy: Coordinate?, r: Coordinate) {
            self.cx = cx
            self.cy = cy
            self.r = r
            super.init()
        }
    }

    final class Ellipse: GraphicsElement {
        package var cx: Coordinate?
        package var cy: Coordinate?
        package var rx: Coordinate
        package var ry: Coordinate

        package init(cx: Coordinate?, cy: Coordinate?, rx: Coordinate, ry: Coordinate) {
            self.cx = cx
            self.cy = cy
            self.rx = rx
            self.ry = ry
            super.init()
        }
    }

    final class Rect: GraphicsElement {
        package var x: Coordinate?
        package var y: Coordinate?
        package var width: Coordinate
        package var height: Coordinate

        package var rx: Coordinate?
        package var ry: Coordinate?

        package init(x: Coordinate? = nil, y: Coordinate? = nil, width: Coordinate, height: Coordinate) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            super.init()
        }
    }

    final class Polyline: GraphicsElement {
        package var points: [Point]

        package init(points: [Point]) {
            self.points = points
            super.init()
        }
    }

    final class Polygon: GraphicsElement {
        package var points: [Point]

        package init(points: [Point]) {
            self.points = points
            super.init()
        }
    }

    // SwiftDraw fork change. Groups and links can span the full XML depth. Release them
    // iteratively just as we build them. A definition may also be retained by ID or by a
    // caller, so only take children from a container when we are its last owner.
    static func releaseChildren(_ children: inout [GraphicsElement]) {
        var pending = children
        children = []
        while !pending.isEmpty {
            var child = pending.removeLast()
            guard isKnownUniquelyReferenced(&child), var container = child as? any ContainerElement else { continue }
            pending.append(contentsOf: container.childElements)
            container.childElements = []
        }
    }

    final class Group: GraphicsElement, ContainerElement {
        // SwiftDraw fork change. Inherited styles inside a definition also have
        // a root. Its relative font metrics must only be computed once.
        package var representsDocumentRoot = false
        package var childElements = [GraphicsElement]()

        deinit { DOM.releaseChildren(&childElements) }
    }
}
