//
//  LayerTree.Builder.FilterImage.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 17/11/26.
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

import SwiftDrawDOM
import Foundation

extension LayerTree.Builder {

    /// The key of an element being drawn by `<feImage>`: reaching it again while it is built is a cycle.
    struct FilterImageKey: Hashable {
        var element: ObjectIdentifier
    }

    /// Filter Effects 1 §9.15: the elements the `<feImage>` primitives of a filter reference, keyed by the
    /// index of the primitive. Each is built as a `<use>` would draw it, in the user space of the element the
    /// filter applies to. The layer tree places it in the primitive subregion. Defer image data and
    /// unresolved references until that subregion is known. Cycles have no entry and paint transparent black.
    func prepareFilterImages(for target: LayerTree.Layer, localImages: inout [LayerTree.Layer]) {
        var hasLocalImage = false
        for (index, primitive) in target.filters.enumerated() {
            guard case .image(let image) = primitive.effect, let href = image.href else { continue }
            // SwiftDraw fork change. Wait for the active filter graph and image subregion
            // before decoding a data URL or reporting an unresolved reference.
            if href.isDataURL {
                target.deferredFilterImages[index] = .embedded(
                    depth: embeddedDocumentDepth,
                    languages: languages
                )
                continue
            }
            if referencedElement(of: image) != nil {
                hasLocalImage = true
            } else if !href.absoluteString.isEmpty {
                target.deferredFilterImages[index] = .unresolved
            }
        }
        if hasLocalImage { localImages.append(target) }
    }

    // An unused local reference can itself name a missing image, label or symbol. Avoid
    // expanding it at all. This also keeps inactive branches out of the shared image cache.
    func resolveLocalFilterImages(in targets: [LayerTree.Layer]) {
        guard !targets.isEmpty else { return }
        let resolver = LayerTree.FilterResolver(size: .init(svg.width, svg.height))
        for target in targets {
            guard SVGResourceBudget.spend() else { return }
            guard let plan = resolver.plan(for: target), !plan.region.isEmpty else { continue }
            for index in plan.tree {
                let primitive = target.filters[index]
                guard case .image(let image) = primitive.effect, let element = referencedElement(of: image) else {
                    continue
                }
                // feImage takes no inputs. Its implicit subregion is the whole filter region.
                let subregion = resolver.makeSubregion(
                    for: primitive,
                    inputs: [],
                    resolved: [],
                    region: plan.region,
                    units: plan.units
                )
                guard !subregion.isEmpty else { continue }
                target.filterImages[index] = building(FilterImageKey(element: ObjectIdentifier(element)), cycle: nil) {
                    buildingContents {
                        makeLayer(from: element, inheriting: makeInheritedState(from: ancestors(of: element)))
                    }
                }
            }
        }
    }

    /// The element an `href` of the form `#id` references; nil for an image or a missing element.
    func referencedElement(of image: DOM.Filter.Image) -> DOM.GraphicsElement? {
        guard let href = image.href,
            href.absoluteString.hasPrefix("#"),
            let id = href.fragmentID, !id.isEmpty
        else { return nil }
        return svg.firstGraphicsElement(with: id)
    }

    /// The containers of `element` within the document, outermost first, whose presentation attributes it
    /// inherits: from the root `<svg>`, through the top-level elements of `<defs>` with an id for an element
    /// within one (the DOM keeps no others there); the root alone when it is not found.
    func ancestors(of element: DOM.GraphicsElement) -> [DOM.GraphicsElement] {
        let key = ObjectIdentifier(element)
        if let cached = recursion.ancestors[key] { return cached }
        var path = [DOM.GraphicsElement]()
        // SwiftDraw fork change. Bound the search for each referenced element and avoid nested calls
        // through deep groups. Keep the current path in document order to preserve inherited style.
        func find(in container: any ContainerElement) -> Bool {
            var stack: [(any ContainerElement, Int)] = [(container, 0)]
            while let (current, index) = stack.popLast() {
                guard SVGResourceBudget.spend() else { return false }
                guard index < current.childElements.count else {
                    if !stack.isEmpty { path.removeLast() }
                    continue
                }
                let child = current.childElements[index]
                if child === element { return true }
                stack.append((current, index + 1))
                if let inner = child as? any ContainerElement {
                    path.append(child)
                    stack.append((inner, 0))
                }
            }
            return false
        }
        var result: [DOM.GraphicsElement] = [svg]
        if find(in: svg) {
            result += path
        } else {
            for root in svg.defs.elements.values where root !== element {
                guard let container = root as? any ContainerElement else { continue }
                path = [root]
                if find(in: container) {
                    result += path
                    break
                }
            }
        }
        recursion.ancestors[key] = result
        return result
    }
}
