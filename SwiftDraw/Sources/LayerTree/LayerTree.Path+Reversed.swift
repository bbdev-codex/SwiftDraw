//
//  LayerTreet.Path+Reversed.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 21/8/22.
//  Copyright 2022 Simon Whitty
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

import SwiftDrawDOM

extension LayerTree.Path {

    func makeNonZero() -> LayerTree.Path {
        let paths = makeNodes().flatMap { $0.windPaths() }
        return LayerTree.Path(paths.flatMap(\.segments))
    }

    var reversed: LayerTree.Path {
        var reversed =
            segments
            .reversed()
            .paired(with: .nextSkippingLast)
            .compactMap { segment, next in
                segment.reversing(to: next.location)
            }

        if let point = segments.lastLocation {
            reversed.insert(.move(to: point), at: 0)
        }

        while reversed.last?.isMove == true {
            reversed.removeLast()
        }

        if segments.last?.isClose == true {
            reversed.append(.close)
        }

        return .init(reversed)
    }
}

private extension LayerTree.Path {

    func makeNodes() -> [SubPathNode] {
        var nodes = [SubPathNode]()

        for p in subpaths {
            // SwiftDraw fork change. Even-odd symbol contours can scan the existing
            // siblings twice, then recursively insert or reparent an entire subtree.
            guard SVGExecution.allows(.recursiveDepth, 1),
                SVGExecution.spend(p.segments.count + 2 * nodes.count)
            else { return [] }
            var node = SubPathNode(p)
            if let idx = nodes.firstIndex(where: { $0.containsNode(node) }) {
                guard nodes[idx].append(node) else { return [] }
            } else {
                if let idx = nodes.firstIndex(where: { node.containsNode($0) }) {
                    // existing node is inside new node
                    guard node.append(nodes[idx]) else { return [] }
                    nodes[idx] = node
                } else {
                    nodes.append(node)
                }
            }
        }
        return nodes
    }
}

#if canImport(CoreGraphics)
import CoreGraphics
#endif

private struct SubPathNode {
    let path: LayerTree.Path
    #if canImport(CoreGraphics)
    let cgPath: CGPath
    let bounds: CGRect
    #else
    let bounds: LayerTree.Rect
    #endif

    let direction: LayerTree.Path.Direction
    var children: [SubPathNode] = []
    private var height = 1

    init(_ path: LayerTree.Path) {
        self.path = path
        self.direction = path.segments.direction

        #if canImport(CoreGraphics)
        self.cgPath = CGProvider().createPath(from: .path(path))
        self.bounds = cgPath.boundingBox
        #else
        self.bounds = path.bounds
        #endif
    }

    mutating func append(_ node: SubPathNode, depth: Int = 1) -> Bool {
        // A larger contour can enclose an already deep tree. Check the resulting
        // height even when insertion itself needs no recursive descent.
        guard SVGExecution.allows(.recursiveDepth, depth + node.height),
            SVGExecution.spend(1 + 2 * children.count)
        else { return false }
        if let idx = children.firstIndex(where: { $0.containsNode(node) }) {
            guard children[idx].append(node, depth: depth + 1) else { return false }
            height = max(height, 1 + children[idx].height)
        } else {
            if let idx = children.firstIndex(where: { node.containsNode($0) }) {
                // existing node is inside new node
                var node = node
                guard node.append(children[idx], depth: depth + 1) else { return false }
                children[idx] = node
                height = max(height, 1 + node.height)
            } else {
                children.append(node)
                height = max(height, 1 + node.height)
            }
        }
        return true
    }

    func windPaths() -> [LayerTree.Path] {
        windPaths(direction)
    }

    func containsNode(_ node: SubPathNode) -> Bool {
        #if canImport(CoreGraphics)
        let provider = CGProvider()
        // Leave touching edges to the original point-in-path test.
        guard bounds.maxX >= node.bounds.minX, node.bounds.maxX >= bounds.minX,
            bounds.maxY >= node.bounds.minY, node.bounds.maxY >= bounds.minY
        else { return false }
        for segment in node.path.segments {
            guard let point = segment.location else { continue }
            guard SVGExecution.spend(path.segments.count) else { return false }
            if cgPath.contains(provider.createPoint(from: point)) {
                return true
            }
        }
        return false
        #else
        return bounds.contains(point: node.bounds.center)
        #endif
    }

    func windPaths(_ direction: LayerTree.Path.Direction) -> [LayerTree.Path] {
        var paths = [LayerTree.Path]()

        if self.direction == direction {
            paths.append(path)
        } else {
            paths.append(path.reversed)
        }

        paths += children.flatMap { $0.windPaths(direction.opposite) }
        return paths
    }
}

private extension Array where Element == LayerTree.Path.Segment {

    var lastLocation: LayerTree.Point? {
        for segment in reversed() {
            if let location = segment.location {
                return location
            }
        }
        return nil
    }
}

private extension LayerTree.Path.Segment {

    func reversing(to point: LayerTree.Point?) -> Self? {
        guard let point = point else { return nil }
        switch self {
        case .move:
            return .move(to: point)
        case .line:
            return .line(to: point)
        case let .cubic(to: _, control1: control1, control2: control2):
            return .cubic(to: point, control1: control2, control2: control1)
        case .close:
            return nil
        }
    }
}
