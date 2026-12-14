//
//  Renderer.SFSymbol+ClipPath.swift
//  SwiftDraw
//
//  Created by SwiftDraw contributors
//  Copyright 2026 Simon Whitty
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

#if canImport(CoreGraphics)
import Foundation
import CoreGraphics
import SwiftDrawDOM

extension SFSymbolRenderer {

    // SwiftDraw fork change. Prepare one group clip in user space. Bounding box units
    // depend on the individual path even when it shares a clip with its siblings.
    struct SymbolClip {
        private let shapes: [LayerTree.ClipShape]
        private let rule: CGPathFillRule
        private let ctm: LayerTree.Transform.Matrix
        private let shared: SymbolOutline?

        init?(
            shapes: [LayerTree.ClipShape],
            rule: LayerTree.FillRule?,
            units: LayerTree.ClipUnits,
            ctm: LayerTree.Transform.Matrix
        ) {
            self.shapes = shapes
            self.rule = rule == .evenodd ? .evenOdd : .winding
            self.ctm = ctm
            switch units {
            case .userSpaceOnUse:
                guard
                    let clip = SFSymbolRenderer.makeUnionedCGPath(
                        from: shapes,
                        preCTM: .identity,
                        postCTM: ctm,
                        rule: self.rule
                    ),
                    !clip.path.isEmpty
                else { return nil }
                shared = clip
            case .objectBoundingBox:
                shared = nil
            }
        }

        func intersect(_ path: LayerTree.Path) -> LayerTree.Path? {
            guard let subject = SymbolOutline(CGProvider().createPath(from: .path(path))),
                !subject.path.isEmpty
            else { return nil }
            let clip: SymbolOutline
            if let shared {
                clip = shared
            } else {
                let bounds = path.bounds
                guard bounds.width > 0, bounds.height > 0 else { return nil }
                let units = LayerTree.Transform.Matrix(
                    a: bounds.width,
                    b: 0,
                    c: 0,
                    d: bounds.height,
                    tx: bounds.minX,
                    ty: bounds.minY
                )
                guard
                    let member = SFSymbolRenderer.makeUnionedCGPath(
                        from: shapes,
                        preCTM: units,
                        postCTM: ctm,
                        rule: rule
                    ),
                    !member.path.isEmpty
                else { return nil }
                clip = member
            }
            guard subject.bounds.intersects(clip.bounds) else { return nil }
            if #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) {
                guard subject.chargePairs(with: clip) else { return nil }
                let result = subject.path.intersection(clip.path, using: rule)
                guard !result.isEmpty else { return nil }
                return SymbolOutline(result)?.makePath()
            }
            // Older systems only support rejecting disjoint bounding boxes.
            return subject.path.boundingBoxOfPath.intersects(clip.path.boundingBoxOfPath) ? path : nil
        }
    }

    private static func makeUnionedCGPath(
        from clipShapes: [LayerTree.ClipShape],
        preCTM: LayerTree.Transform.Matrix,
        postCTM: LayerTree.Transform.Matrix,
        rule: CGPathFillRule
    ) -> SymbolOutline? {
        let provider = CGProvider()
        // Joining subpaths can erase the overlap when windings oppose or the clip
        // rule is even-odd. Apply the rule to each silhouette separately.
        func silhouette(_ member: LayerTree.ClipShape) -> CGPath? {
            guard SVGExecution.spend(1 + member.shape.geometryWork) else { return nil }
            let combined = preCTM.concatenated(member.transform).concatenated(postCTM)
            var transform = provider.createTransform(from: combined)
            let path = provider.createPath(from: member.shape)
            return path.copy(using: &transform) ?? CGMutablePath()
        }
        if #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) {
            // Merge pairs of similar sizes to avoid a chain of growing intermediate paths.
            func union(_ members: ArraySlice<LayerTree.ClipShape>) -> SymbolOutline? {
                guard let first = members.first else { return nil }
                guard members.count > 1 else {
                    guard let path = silhouette(first) else { return nil }
                    return SymbolOutline(path)
                }
                let split = members.count / 2
                guard let left = union(members.prefix(split)),
                    let right = union(members.dropFirst(split))
                else { return nil }
                return left.union(right, using: rule)
            }
            return union(clipShapes[...])
        }
        let combined = CGMutablePath()
        for member in clipShapes {
            guard let path = silhouette(member) else { return nil }
            combined.addPath(path)
        }
        return SymbolOutline(combined)
    }
}
#endif
