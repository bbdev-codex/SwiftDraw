//
//  LayerTree.Builder.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 4/6/17.
//  Copyright 2020 WhileLoop Pty Ltd. All rights reserved.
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

// Convert a DOM.SVG into a layer tree

import SwiftDrawDOM
import SwiftDrawWOFF
import Foundation

extension LayerTree {

    struct Builder {

        let svg: DOM.SVG
        // SwiftDraw fork change. A referenced element still uses its document's root units.
        let document: DOM.DocumentLengths
        let definitions: DefinitionIndex
        private let fontFaces: FontFaceIndex
        /// The user's preferred languages for `systemLanguage` (BCP 47 tags, most preferred first).
        let languages: [String]
        /// A disabled filter must not resolve references, consume expansion work or hide its target.
        let filtersEnabled: Bool
        /// The SF Symbols backend combines individual clip silhouettes with boolean path operations.
        /// Other backends concatenate paths, so overlapping children may require an opacity mask.
        var unionsClipShapes = false

        private typealias ImagePayload = (mimeType: String, data: Data)

        // The use, mask, pattern and marker elements being built. Reaching one again is a cycle.
        private final class Active {
            var elements = Set<AnyHashable>()
            var depth = 0
            var switchDepth = 0
            var embeddedFonts = [DOM.FontFace.Source: Result<LayerTree.TextAttributes.Font, any Swift.Error>]()
            var imagePayloads = [ObjectIdentifier: (value: ImagePayload?, reported: Bool)]()
            let imageMeasurements = ImageMeasurements()
            var total = 0
            var hasBlends = false
            var hasBackdropBlends = false
        }
        private let active = Active()
        var hasBlends: Bool { active.hasBlends }
        // Document boundaries isolate reference names but cannot reset the native call-stack budget.
        let ancestorDepth: Int
        var embeddedDocumentDepth: Int { ancestorDepth + active.depth + active.switchDepth + 1 }
        // References dropped because they are recursive, found once per document.
        let recursion = Recursion()
        // The clip paths being resolved (SD8): cycles are dropped without spending the reference budget.
        let activeClips = ActiveClipSet()
        // Bounds the elements visited measuring objectBoundingBox clips and mask regions (SD8).
        let measurement = MeasurementBudget()

        /// References nested deeper than this are dropped: each level costs native stack.
        static let maxReferenceDepth = 16
        /// References expanded beyond this in one document are dropped: fan-out without a cycle,
        /// such as each level using the previous one several times, grows exponentially.
        static let maxReferences = 20_000

        init(
            svg: DOM.SVG,
            languages: [String] = Builder.preferredLanguages,
            ancestorDepth: Int = 0,
            filtersEnabled: Bool = true
        ) {
            self.ancestorDepth = ancestorDepth
            self.filtersEnabled = filtersEnabled
            self.svg = svg
            self.document = DOM.DocumentLengths(
                root: DOM.presentationAttributes(for: svg, styles: svg.styles),
                viewport: .init(width: svg.width, height: svg.height)
            )
            self.definitions = DefinitionIndex(svg.defs)
            self.fontFaces = FontFaceIndex(svg.styles)
            self.languages = languages
        }

        /// The system's preferred languages on Apple platforms; `en` elsewhere, where the locale
        /// environment rarely reflects a reader's preference.
        static var preferredLanguages: [String] {
            #if canImport(Darwin)
            let languages = Locale.preferredLanguages
            return languages.isEmpty ? ["en"] : languages
            #else
            return ["en"]
            #endif
        }

        /// Builds a referenced use, mask, pattern or marker, or returns `cycle` when the reference is
        /// already being built or exceeds the depth or document budget.
        func building<R>(_ key: some Hashable, cycle: R, _ build: () throws -> R) rethrows -> R {
            // SwiftDraw fork change. A checked load reports excessive expansion to its caller.
            // Cycles still end locally, and direct builder users retain the original hard ceilings.
            guard !active.elements.contains(key),
                SVGResourceBudget.allows(.referenceDepth, ancestorDepth + active.depth + 1),
                SVGResourceBudget.consume(.references, 1),
                ancestorDepth + active.depth < Self.maxReferenceDepth,
                active.total < Self.maxReferences,
                active.elements.insert(key).inserted
            else { return cycle }
            active.depth += 1
            active.total += 1
            defer {
                active.elements.remove(key)
                active.depth -= 1
            }
            return try build()
        }

        func makeLayer() -> Layer {
            makeLayer(svg: svg, inheriting: State())
        }

        /// Each embedded document has its own backdrop, even inside a deferred filter image.
        /// Resolve blends in its viewport before placing it in the surrounding layer tree.
        func makeDocumentLayer() -> Layer {
            let root = makeLayer()
            #if canImport(CoreGraphics)
            if active.hasBackdropBlends {
                CGBackdropBlends.prepare(in: root, size: LayerTree.Size(svg.width, svg.height))
            }
            #endif
            return root
        }

        /// SVG 1.1 §11.6.2. Skip a wholly hidden leaf before a filter such as feFlood can paint it.
        /// A text element can have descendants that restore visibility.
        func isHiddenLeaf(_ element: DOM.GraphicsElement, _ state: State) -> Bool {
            if let text = element as? DOM.Text {
                return state.opacity == 0 || (state.visibility != .visible && !hasVisibleText(in: text))
            }
            guard state.visibility != .visible else { return false }
            return Self.makeShape(from: element) != nil || element is DOM.Image
        }

        func makeLayer(svg: DOM.SVG, inheriting previousState: State) -> Layer {
            // a root removed by `display` has no viewport mapping either
            let attributes = DOM.presentationAttributes(for: svg, styles: self.svg.styles)
            guard attributes.display != DOM.DisplayMode.none else { return Layer() }
            let l = makeLayer(from: svg, inheriting: previousState) { root in
                // SwiftDraw treats the document's CSS background as viewport paint, including
                // letterboxing and negative viewBox origins. Include it before measuring the
                // filter region. Inline nested SVG elements do not add a document background.
                guard let color = attributes.backgroundColor, color != .none,
                    (attributes.visibility ?? previousState.visibility) == .visible
                else { return }
                let viewport = Builder.makeViewportClip(
                    viewBox: svg.viewBox,
                    width: svg.width,
                    height: svg.height,
                    preserveAspectRatio: svg.preserveAspectRatio
                )
                let current = attributes.color.flatMap { $0 == .currentColor ? nil : $0 } ?? previousState.color
                let fill = FillAttributes(color: Color.create(from: color, current: current), rule: .nonzero)
                let stroke = StrokeAttributes(color: .none, width: 0, cap: .butt, join: .miter, miterLimit: 4)
                root.contents.insert(.shape(.rect(within: viewport, radii: .zero), stroke, fill), at: 0)
            }
            // SVG 2: the root's own `transform` applies outside the viewBox mapping, in the viewport,
            // where its transform-origin percentages resolve. The outermost <svg> has a CSS box, so its
            // transform-origin defaults to `50% 50%` rather than `0 0` (as in resvg and browsers).
            let rootTransform = Builder.createTransforms(
                from: attributes.transform ?? [],
                origin: attributes.transformOrigin ?? .init(x: .fraction(0.5), y: .fraction(0.5)),
                viewport: LayerTree.Size(LayerTree.Float(svg.width), LayerTree.Float(svg.height))
            )
            l.transform =
                rootTransform
                + Builder.makeTransform(
                    x: svg.x,
                    y: svg.y,
                    viewBox: svg.viewBox,
                    width: svg.width,
                    height: svg.height,
                    preserveAspectRatio: svg.preserveAspectRatio
                )
            // `slice` lets the viewBox overflow the viewport, which clips it (also when drawn into a larger context).
            // layer.clip applies after layer.transform, so the viewport is expressed in viewBox space.
            if let par = svg.preserveAspectRatio, par.align != .none, par.meetOrSlice == .slice {
                let viewport = Builder.makeViewportClip(
                    viewBox: svg.viewBox,
                    width: svg.width,
                    height: svg.height,
                    preserveAspectRatio: par
                )
                let viewportClip = [ClipShape(shape: .rect(within: viewport, radii: .zero), transform: .identity)]
                if l.clip.isEmpty {
                    l.clip = viewportClip
                } else {
                    // the root's own clip-path and the viewport both apply: layer clips are unioned, so
                    // the viewport clips an outer layer holding the root layer, which keeps its clip-path
                    let outer = Layer()
                    outer.transform = l.transform
                    outer.clip = viewportClip
                    l.transform = []
                    outer.contents = [.layer(l)]
                    return outer
                }
            }
            return l
        }

        static func makeTransform(
            x: DOM.Coordinate?,
            y: DOM.Coordinate?,
            viewBox: DOM.SVG.ViewBox?,
            width: DOM.Coordinate,
            height: DOM.Coordinate,
            preserveAspectRatio: DOM.PreserveAspectRatio? = nil
        ) -> [LayerTree.Transform] {
            let fit = makeViewBoxFit(
                viewBox: viewBox,
                width: width,
                height: height,
                preserveAspectRatio: preserveAspectRatio
            )
            let position = LayerTree.Transform.translate(tx: (x ?? 0) + fit.tx, ty: (y ?? 0) + fit.ty)
            let scale = LayerTree.Transform.scale(sx: fit.sx, sy: fit.sy)
            let translate = LayerTree.Transform.translate(tx: -fit.viewBox.x, ty: -fit.viewBox.y)

            var transform: [LayerTree.Transform] = []

            if position != .translate(tx: 0, ty: 0) {
                transform.append(position)
            }

            if scale != .scale(sx: 1, sy: 1) {
                transform.append(scale)
            }

            if translate != .translate(tx: 0, ty: 0) {
                transform.append(translate)
            }

            return transform
        }

        /// Maps the viewBox into the `width` x `height` viewport (SVG 1.1 §7.8, `preserveAspectRatio`):
        /// `viewport = (user - viewBox.origin) * scale + offset`. A missing or empty viewBox is the viewport itself.
        static func makeViewBoxFit(
            viewBox: DOM.SVG.ViewBox?,
            width: DOM.Coordinate,
            height: DOM.Coordinate,
            preserveAspectRatio: DOM.PreserveAspectRatio?
        ) -> (
            viewBox: DOM.SVG.ViewBox, sx: LayerTree.Float, sy: LayerTree.Float, tx: LayerTree.Float, ty: LayerTree.Float
        ) {
            var box = DOM.SVG.ViewBox(x: 0, y: 0, width: .init(width), height: .init(height))
            if let viewBox, viewBox.x.isFinite, viewBox.y.isFinite,
                viewBox.width.isFinite, viewBox.height.isFinite,
                viewBox.width > 0, viewBox.height > 0
            {
                box = viewBox
            }
            // an empty or non-finite viewport (or one that overflows the fit) has no mapping: identity
            guard box.width > 0, box.height > 0, width > 0, height > 0 else {
                return (box, 1, 1, 0, 0)
            }
            let fit = (preserveAspectRatio ?? .default).fit(
                contentWidth: box.width,
                contentHeight: box.height,
                viewportWidth: .init(width),
                viewportHeight: .init(height)
            )
            // the free space of an exact fit is only rounding noise
            let tx = abs(fit.tx) < 1e-4 ? 0 : fit.tx
            let ty = abs(fit.ty) < 1e-4 ? 0 : fit.ty
            guard [fit.sx, fit.sy, tx, ty].allSatisfy(\.isFinite), fit.sx > 0, fit.sy > 0 else {
                return (DOM.SVG.ViewBox(x: 0, y: 0, width: .init(width), height: .init(height)), 1, 1, 0, 0)
            }
            return (box, fit.sx, fit.sy, tx, ty)
        }

        /// The viewport of a nested `<svg>` in the coordinates of its contents (the viewBox space),
        /// where its `overflow: hidden` clip applies. Larger than the viewBox when `meet` letterboxes it.
        static func makeViewportClip(
            viewBox: DOM.SVG.ViewBox?,
            width: DOM.Coordinate,
            height: DOM.Coordinate,
            preserveAspectRatio: DOM.PreserveAspectRatio?
        ) -> LayerTree.Rect {
            let fit = makeViewBoxFit(
                viewBox: viewBox,
                width: width,
                height: height,
                preserveAspectRatio: preserveAspectRatio
            )
            return LayerTree.Rect(
                x: fit.viewBox.x - fit.tx / fit.sx,
                y: fit.viewBox.y - fit.ty / fit.sy,
                width: LayerTree.Float(width) / fit.sx,
                height: LayerTree.Float(height) / fit.sy
            )
        }

        func makeLayer(
            from root: DOM.GraphicsElement,
            inheriting previousState: State,
            asChild: Bool = false,
            addBackground: (Layer) -> Void = { _ in }
        ) -> Layer {
            // `isFiltered`: the element or an ancestor has a filter, so text measures its bounding box
            // for an objectBoundingBox filter region
            var stack: [(DOM.GraphicsElement, State, Layer?, isFiltered: Bool)] = [(root, previousState, nil, false)]
            var resultLayer: Layer? = nil
            var localImages = [Layer]()

            while let (currentElement, currentState, parentLayer, parentIsFiltered) = stack.popLast() {
                guard SVGResourceBudget.consume(.layers, 1) else { return Layer() }
                // A switch, marker, pattern or mask builds each child in a separate walk. It
                // still needs the same viewport mapping and symbol handling as an inline child.
                // Only a reference (use or feImage) can draw a symbol as the root of a walk.
                let isChild = asChild || parentLayer != nil
                let nested = isChild ? currentElement as? DOM.SVG : nil
                if (isChild && currentElement is DOM.Symbol) || nested?.hasViewport() == false {
                    if parentLayer == nil { return Layer() }
                    continue
                }
                let newState = createState(for: currentElement, inheriting: currentState)
                // SVG 1.1 §11.6.2: `display="none"` removes the element and its whole subtree from rendering,
                // before any transform, clip, mask, filter or opacity is built for it;
                // SVG 2 §5.8: so does a conditional processing attribute that evaluates to false
                if newState.display == .none || !currentElement.passesConditions(languages: languages)
                    || isHiddenLeaf(currentElement, newState)
                {
                    if parentLayer == nil {
                        resultLayer = Layer()
                    }
                    continue
                }
                // a `filter` whose url() references are all missing removes the element (as resvg)
                guard
                    let (layer, contentLayer) = makeBaseLayer(
                        from: currentElement,
                        with: newState,
                        localImages: &localImages
                    )
                else {
                    if parentLayer == nil {
                        resultLayer = Layer()
                    }
                    continue
                }

                let isFiltered = parentIsFiltered || !layer.filters.isEmpty
                let filteredLayer = isFiltered ? contentLayer : nil
                if let contents = makeContents(from: currentElement, with: newState, filteredLayer: filteredLayer) {
                    contentLayer.appendContents(contents)
                } else if let container = currentElement as? any ContainerElement {
                    // Push children in reverse so they are processed in the original order
                    guard SVGResourceBudget.spend(container.childElements.count) else { return Layer() }
                    for child in container.childElements.reversed() {
                        stack.append((child, newState, contentLayer, isFiltered))
                    }
                }

                let placed = nested.map { makeNestedSVGLayer(layer, svg: $0) } ?? layer
                if let parent = parentLayer {
                    parent.appendContents(.layer(placed))
                } else {
                    resultLayer = placed
                }
            }

            // A filter on a group needs its children's bounds. Resolve image references before
            // leaving this invocation so the active use, marker and filter cycle guards still apply.
            let layer = resultLayer!
            addBackground(layer)
            resolveLocalFilterImages(in: localImages)
            return layer
        }

        /// The layer of an element and the layer its contents go into: the same layer, unless the `filter`
        /// list has more than one entry. Each entry is then a layer of its own, the first innermost, so they
        /// apply in order, each with its own filter region. nil when the element is not rendered.
        func makeBaseLayer(
            from element: DOM.GraphicsElement,
            with state: State,
            localImages: inout [Layer]
        ) -> (layer: Layer, contents: Layer)? {
            // transform and mask may come from CSS as well as attributes
            let attributes = DOM.presentationAttributes(for: element, styles: svg.styles)
            guard let filters = makeFilters(for: attributes, with: state) else { return nil }
            let l = Layer()
            l.class = element.class
            l.transform = createTransforms(from: attributes)
            l.mask = createMaskLayer(for: element, attributes: attributes, state: state)
            // clip-rule comes from the <clipPath> contents and objectBoundingBox units are resolved
            // here, so every clip reaches the renderers in user space (SVG 1.1 §14.3.5)
            if let clip = makeClip(for: element, state: state) {
                apply(clip, to: l)
            }
            l.opacity = state.opacity
            // Blending and isolation apply once to the entire painted element. Neither is inherited.
            if let mode = attributes.mixBlendMode, mode != .blend(.normal) {
                l.blend = .mix(mode)
                active.hasBlends = true
                if mode.needsBackdrop { active.hasBackdropBlends = true }
            }
            l.isolated = attributes.isolation == true
            var contents = l
            if let last = filters.last {
                l.filters = last.primitives
                l.filterRegion = last.region
                prepareFilterImages(for: l, localImages: &localImages)
                for filter in filters.dropLast().reversed() {
                    guard SVGResourceBudget.consume(.layers, 1) else { return nil }
                    let inner = Layer()
                    inner.filters = filter.primitives
                    inner.filterRegion = filter.region
                    prepareFilterImages(for: inner, localImages: &localImages)
                    contents.appendContents(.layer(inner))
                    contents = inner
                }
            }
            return (l, contents)
        }

        func makeContents(
            from element: DOM.GraphicsElement,
            with state: State,
            filteredLayer: Layer? = nil
        ) -> Layer.Contents? {
            // SVG 1.1 §11.6.2: `visibility` hides graphics only; a child may set `visible` again
            let isVisible = state.visibility == .visible
            if let shape = Builder.makeShape(from: element) {
                guard isVisible else { return nil }
                // SwiftDraw fork change. Shape rendering applies to authored shapes, not to the
                // outlines or decorations that the text and label builders turn into paths.
                let contents = makeShapeContents(
                    from: shape,
                    with: state,
                    pathLength: element.pathLength,
                    crispEdges: state.shapeRendering == .crispEdges
                )
                return makePaintedContents(contents, for: element, with: state)
            } else if let text = element as? DOM.Text {
                return makeTextContents(from: text, with: state, filteredLayer: filteredLayer)
            } else if let object = element as? DOM.ForeignObject {
                return makeLabelContents(from: object, with: state)
            } else if let image = element as? DOM.Image {
                guard isVisible, (image.width ?? 1) > 0, (image.height ?? 1) > 0 else { return nil }
                guard let payload = imagePayload(for: image, reportMissing: !state.fullyTransparent) else { return nil }
                do {
                    let attributes = DOM.presentationAttributes(for: image, styles: svg.styles)
                    return try Builder.makeImageContents(
                        from: image,
                        languages: languages,
                        depth: embeddedDocumentDepth,
                        filtersEnabled: filtersEnabled,
                        overflow: attributes.overflow ?? .hidden,
                        payload: payload,
                        measurements: active.imageMeasurements
                    )
                } catch {
                    if !state.fullyTransparent { LogSink.missingContent("Could not decode an embedded image.") }
                    return nil
                }
            } else if let use = element as? DOM.Use {
                // A hidden use can still reference a child that restores visibility.
                // Resolve it as usual and report a missing target only for a visible use.
                do {
                    return try makeUseLayerContents(from: use, with: state)
                } catch {
                    if isVisible, !state.fullyTransparent, case .invalid(let reason) = error, SVGResourceBudget.spend(0)
                    {
                        LogSink.missingContent(reason)
                    }
                    return nil
                }
            } else if let sw = element as? DOM.Switch {
                // A switch can also be reached through a reference, outside its XML ancestor chain.
                guard SVGResourceBudget.allows(.recursiveDepth, ancestorDepth + active.switchDepth + 1),
                    ancestorDepth + active.switchDepth < 16
                else { return .layer(Layer()) }
                active.switchDepth += 1
                defer { active.switchDepth -= 1 }
                return makeSwitchContents(from: sw, with: state)
            }

            return nil
        }

        // SwiftDraw fork change. A use can ask for the box before or after
        // the image itself. Parse the same payload in either order.
        func intrinsicSize(for image: DOM.Image) -> LayerTree.Size? {
            let measurements = active.imageMeasurements
            let id = ObjectIdentifier(image)
            if let cached = measurements.sizes[id] { return cached }
            guard let payload = imagePayload(for: image, reportMissing: false) else { return nil }
            var size: LayerTree.Size?
            if payload.mimeType == "image/svg+xml" {
                guard embeddedDocumentDepth <= Self.maxReferenceDepth,
                    SVGResourceBudget.allows(.referenceDepth, embeddedDocumentDepth)
                else { return nil }
                size = try? measurements.measureSVG(payload.data, in: image)
            } else {
                #if canImport(CoreGraphics)
                size = LayerTree.Image(mimeType: payload.mimeType, data: payload.data)?.bitmap.intrinsicSize()
                #endif
            }
            measurements.sizes[id] = .some(size)
            return size
        }

        // SwiftDraw fork change. Each use of an image definition shares its bytes,
        // including a failed data URL. An embedded SVG still builds at the current
        // reference depth, with its own viewport and document resource charges.
        private func imagePayload(for image: DOM.Image, reportMissing: Bool) -> ImagePayload? {
            let key = ObjectIdentifier(image)
            let payload: ImagePayload?
            if let cached = active.imagePayloads[key] {
                // A transparent instance can discover a missing resource before its first visible use.
                if cached.value != nil || cached.reported || !reportMissing { return cached.value }
                payload = nil
            } else {
                payload = image.href.decodedData
                guard SVGResourceBudget.spend(0) else { return nil }
            }
            let report = payload == nil && reportMissing
            active.imagePayloads[key] = (payload, report)
            if report {
                LogSink.missingContent(
                    image.href.isDataURL
                        ? "Could not decode an embedded image." : "An image names an external resource."
                )
            }
            return payload
        }

        func makeClipShapes(for element: DOM.GraphicsElement) -> [ClipShape] {
            guard case .shapes(let shapes, _) = makeClip(for: element) else { return [] }
            return shapes
        }

        func createMaskLayer(for element: DOM.GraphicsElement) -> Layer? {
            createMaskLayer(for: element, attributes: DOM.presentationAttributes(for: element, styles: svg.styles))
        }

        /// `attributes` is the cascade of `element`: its `mask` may come from a stylesheet rule.
        /// `state` is the element's, to measure the bounding box of text.
        func createMaskLayer(
            for element: DOM.GraphicsElement,
            attributes: DOM.PresentationAttributes,
            state: State? = nil
        ) -> Layer? {
            guard let maskId = attributes.mask?.fragmentID,
                let mask = definitions.masks[maskId],
                !isInvalid(element, .mask)
            else { return nil }

            // SVG 1.1 §14.4: maskUnits places the mask region, maskContentUnits the contents
            let regionUnits = mask.maskUnits ?? .objectBoundingBox
            let contentUnits = mask.maskContentUnits ?? .userSpaceOnUse
            let bounds =
                (regionUnits == .objectBoundingBox || contentUnits == .objectBoundingBox)
                ? makeBoundingBox(for: element, state: state) : nil
            // a bounding box that cannot be measured (text without CoreText): ignore the mask
            if contentUnits == .objectBoundingBox && bounds == nil { return nil }

            // A mask reached again inside itself is invalid, so the element it is on is not masked
            return building(ObjectIdentifier(mask), cycle: nil) { () -> Layer? in
                buildingContents {
                    let l = Layer()
                    if DOM.presentationAttributes(for: mask, styles: svg.styles).maskType == .alpha {
                        l.maskType = .alpha
                    } else if makeColorInterpolation(for: mask) == .linearRGB {
                        l.maskType = .linearLuminance
                    }

                    let content = Layer()
                    if contentUnits == .objectBoundingBox, let bounds {
                        // an empty bounding box masks everything away
                        guard bounds.width > 0, bounds.height > 0 else { return l }
                        content.transform = [
                            .matrix(
                                Transform.Matrix(
                                    a: bounds.width,
                                    b: 0,
                                    c: 0,
                                    d: bounds.height,
                                    tx: bounds.x,
                                    ty: bounds.y
                                )
                            )
                        ]
                    }

                    // SwiftDraw fork change. Both the region and its contents
                    // inherit the font metrics of the mask's own ancestors.
                    var maskState = createState(for: mask, inheriting: makeInheritedState(from: mask.ancestors))
                    let region = makeMaskRegion(for: mask, bounds: bounds, font: maskState.metrics)
                    if let region, !(region.width > 0 && region.height > 0) { return l }

                    // SVG 1.1 §11.5: `display` does not apply to `<mask>`; only its children can be hidden
                    maskState.display = .inline
                    for child in mask.childElements {
                        guard SVGResourceBudget.spend() else { return nil }
                        content.appendContents(.layer(makeLayer(from: child, inheriting: maskState, asChild: true)))
                    }

                    if let region {
                        let clipped = Layer()
                        clipped.clip = [ClipShape(shape: .rect(within: region, radii: .zero), transform: .identity)]
                        clipped.appendContents(.layer(content))
                        l.appendContents(.layer(clipped))
                    } else if content.transform.isEmpty {
                        content.contents.forEach(l.appendContents)
                    } else {
                        l.appendContents(.layer(content))
                    }

                    return l
                }
            }
        }

        // `filter` is not inherited: it applies once, to the element that references it.
        // Each url() and filter function in the list is one filter, applied in order. A url() to a missing
        // <filter> is skipped; when every entry is such a url() the element is not rendered (nil), as resvg.
        func makeFilters(
            for attributes: DOM.PresentationAttributes,
            with state: State
        ) -> [(primitives: [FilterPrimitive], region: FilterRegion)]? {
            guard filtersEnabled, let values = attributes.filter else { return [] }
            // A filter list is represented by nested drawing layers.
            guard SVGResourceBudget.allows(.recursiveDepth, values.count) else { return nil }
            var filters = [(primitives: [FilterPrimitive], region: FilterRegion)]()
            var hasMissingURL = false
            for value in values {
                switch value {
                case .url(let url):
                    if let filterId = url.fragmentID,
                        let filter = definitions.filters[filterId]
                    {
                        let filter = resolvingHref(filter)
                        guard SVGResourceBudget.spend(16 * filter.primitives.count) else { return nil }
                        // Filter Effects 1 §5.1: a filter without primitives paints transparent black, hiding the element
                        let primitives =
                            filter.primitives.isEmpty
                            ? [DOM.Filter.Primitive(effect: .flood(color: .keyword(.black), opacity: 0))]
                            : filter.primitives
                        filters.append((primitives, makeFilterRegion(for: filter)))
                    } else {
                        hasMissingURL = true
                    }
                case .function(let function):
                    // Invalid filter values leave the element unfiltered. Never
                    // apply just a prefix of the list or hide the source.
                    guard let filter = Self.makeFilter(for: function, with: state, document: document) else {
                        LogSink.warning("Ignoring a filter list with a non-finite length.")
                        return []
                    }
                    filters.append(filter)
                }
            }
            if filters.isEmpty && hasMissingURL {
                return nil
            }
            return filters
        }

        // SVG 1.1 §15.5 (dropped by Filter Effects 1, followed by resvg): attributes the filter leaves unset,
        // and its primitives when it has none, come from the filter its href references, and so on along the chain
        func resolvingHref(_ filter: DOM.Filter) -> DOM.Filter {
            guard filter.href != nil else { return filter }
            let resolved = DOM.Filter(id: filter.id)
            resolved.viewport = filter.viewport
            func inherit(from source: DOM.Filter) {
                func edge(_ key: String, _ property: ReferenceWritableKeyPath<DOM.Filter, DOM.Coordinate?>) {
                    guard resolved[keyPath: property] == nil, let value = source[keyPath: property] else { return }
                    resolved[keyPath: property] = value
                    if source.percentageAttributes.contains(key) { resolved.percentageAttributes.insert(key) }
                }
                edge("x", \.x)
                edge("y", \.y)
                edge("width", \.width)
                edge("height", \.height)
                if resolved.primitives.isEmpty { resolved.primitives = source.primitives }
                resolved.filterUnits = resolved.filterUnits ?? source.filterUnits
                resolved.primitiveUnits = resolved.primitiveUnits ?? source.primitiveUnits
            }
            inherit(from: filter)

            var visited: Set<String> = [filter.id]
            var href = filter.href
            while let id = href?.fragmentID, visited.insert(id).inserted,
                let referenced = definitions.filters[id]
            {
                guard SVGResourceBudget.consume(.references, 1) else { break }
                inherit(from: referenced)
                href = referenced.href
            }
            return resolved
        }

        func makeFilterRegion(for filter: DOM.Filter) -> FilterRegion {
            // Resolve the user-space edges once, in the defining document. An embedded SVG may
            // be drawn by a command generator with an entirely different outer viewport.
            let viewport = userSpaceViewport(filter.viewport)
            func edge(_ key: String, _ value: DOM.Coordinate?, _ extent: Float, _ fallback: Float) -> Float? {
                guard filter.filterUnits == .userSpaceOnUse else { return value }
                guard let value else { return fallback * extent }
                return filter.percentageAttributes.contains(key) ? value * extent : value
            }
            return FilterRegion(
                x: edge("x", filter.x, viewport.width, -0.1),
                y: edge("y", filter.y, viewport.height, -0.1),
                width: edge("width", filter.width, viewport.width, 1.2),
                height: edge("height", filter.height, viewport.height, 1.2),
                units: filter.filterUnits == .userSpaceOnUse ? .userSpaceOnUse : .objectBoundingBox,
                primitiveUnits: filter.primitiveUnits == .objectBoundingBox ? .objectBoundingBox : .userSpaceOnUse
            )
        }
    }
}

extension LayerTree.Builder {

    /// `bounds` is the bounding box of the geometry being stroked; when it has no width or height a
    /// paint server with objectBoundingBox units gives way to its fallback colour (SVG 2 §8.10).
    func makeStrokeAttributes(
        with state: State,
        bounds: LayerTree.Rect? = nil,
        shape: LayerTree.Shape? = nil,
        pathLength: DOM.Float? = nil
    ) -> LayerTree.StrokeAttributes {
        let stroke: LayerTree.StrokeAttributes.Stroke

        if state.strokeWidth > 0.0 {
            switch resolveFallback(state.stroke, bounds: bounds) {
            case .color(let c):
                let color = LayerTree.Color
                    .create(from: c, current: state.color)
                    .withAlpha(state.strokeOpacity).maybeNone()
                stroke = .color(color)
            case .url(let paintId):
                if let id = paintId.fragmentID, let element = definitions.patterns[id] {
                    stroke = .pattern(makePattern(for: element, bounds: bounds))
                } else {
                    switch makeGradientPaint(for: paintId) {
                    case .linear(let gradient):
                        stroke = .linearGradient(gradient)
                    case .radial(let gradient):
                        stroke = .radialGradient(gradient)
                    case .color(let color):
                        stroke = .color(color.withAlpha(state.strokeOpacity).maybeNone())
                    case nil:
                        stroke = .color(.none)
                    }
                }
            case .urlWithFallback, .contextFill, .contextStroke:
                stroke = .color(.none)  // resolved to .url or .color above
            }
        } else {
            stroke = .color(.none)
        }

        let dashes: (lengths: [LayerTree.Float], offset: LayerTree.Float, components: Int)
        if case .color(.none) = stroke {
            dashes = ([], 0, 0)
        } else {
            dashes = makeDashPattern(with: state, shape: shape, pathLength: pathLength)
        }
        return LayerTree.StrokeAttributes(
            color: stroke,
            width: state.strokeWidth,
            cap: state.strokeLineCap,
            join: state.strokeLineJoin,
            miterLimit: state.strokeLineMiterLimit,
            dashArray: dashes.lengths,
            dashOffset: dashes.offset,
            dashComponentCount: dashes.components,
            opacity: state.strokeOpacity
        )
    }

    /// Length of the viewport diagonal / sqrt(2), the reference for percentages (SVG 1.1 §7.10).
    var viewportDiagonal: LayerTree.Float {
        let w: LayerTree.Float
        let h: LayerTree.Float
        if let viewBox = svg.viewBox {
            w = viewBox.width
            h = viewBox.height
        } else {
            w = LayerTree.Float(svg.width)
            h = LayerTree.Float(svg.height)
        }
        return DOM.DocumentLengths.normalizedDiagonal(w, h)
    }

    func makeDashLength(_ length: DOM.DashLength, font: DOM.FontMetrics) -> LayerTree.Float {
        Self.resolve(length, font: font, viewportDiagonal: viewportDiagonal, document: document) ?? 0
    }

    /// A length in user units: `em` against the font-size, a percentage against the viewport diagonal.
    static func resolve(
        _ length: DOM.DashLength,
        font: DOM.FontMetrics,
        viewportDiagonal: LayerTree.Float,
        document: DOM.DocumentLengths
    ) -> LayerTree.Float? {
        let result: LayerTree.Float
        switch length {
        case .absolute(let value): result = value
        case .percentage(let value): result = value / 100 * viewportDiagonal
        case .em(let value): result = value * font.size
        case .document(let length): return length.resolve(in: document, font: font)
        }
        return result.isFinite ? result : nil
    }

    // SwiftDraw fork change. Calibrate absolute lengths in local coordinates (SVG 2 §9.6.1).
    // Percentages stay relative to the viewport and a zero author length scales only nonzero values.
    private func makeDashPattern(
        with state: State,
        shape: LayerTree.Shape?,
        pathLength: DOM.Float?
    ) -> (lengths: [LayerTree.Float], offset: LayerTree.Float, components: Int) {
        guard !state.strokeDashArray.isEmpty, SVGResourceBudget.spend(state.strokeDashArray.count * 4) else {
            return ([], 0, 0)
        }
        let measure = shape?.dashMeasurement(calibrated: pathLength != nil)
        let measured = measure?.length ?? 0
        let scale = pathLength.map { measured > 0 ? measured / Double($0) : 1 } ?? 1
        func calibrated(_ length: DOM.DashLength) -> LayerTree.Float {
            let value = makeDashLength(length, font: state.metrics)
            if case .percentage = length { return value }
            guard scale != 1, value != 0 else { return value }
            // A native dash must be finite. An infinite component extends beyond the entire path.
            let absolute = abs(Double(value)) * scale
            let finite = absolute.isFinite ? absolute : measured * 2 + 1
            let result = max(Float.leastNormalMagnitude, min(Float(finite), Float.greatestFiniteMagnitude))
            return value < 0 ? -result : result
        }

        // SVG 1.1 §11.4: odd-length lists repeat to even length and a zero sum renders solid.
        var lengths = state.strokeDashArray.map(calibrated)
        guard lengths.allSatisfy({ $0 >= 0 && $0.isFinite }), lengths.contains(where: { $0 > 0 }) else {
            return ([], 0, 0)
        }
        if lengths.count % 2 == 1 {
            lengths += lengths
        }

        // Very small dashes or a large authored length can produce unbounded native geometry.
        // Account for the upper bound in Double, before any path is handed to a renderer.
        let period = lengths.reduce(0.0) { $0 + Double($1) }
        let restarts = max(0, (measure?.subpaths ?? 0) - 1)
        let periods = ((measure?.upperBound ?? 0) / period).rounded(.up) + Double(restarts)
        let components = periods * Double(lengths.count)
        guard let count = Int(exactly: components) else {
            // An unrepresentable count exceeds even a caller-supplied Int.max limit.
            _ = SVGResourceBudget.consume(.pathSegments, -1)
            return ([], 0, 0)
        }
        guard SVGResourceBudget.consume(.pathSegments, count) else { return ([], 0, 0) }
        let offset = calibrated(state.strokeDashOffset)
        return (lengths, offset.isFinite ? offset : 0, count)
    }

    /// SVG 1.1 §11.2: a paint server that resolves wins; otherwise the fallback colour (`none` paints nothing).
    /// A paint server with objectBoundingBox units does not resolve on a `bounds` with no width or
    /// height, such as a horizontal or vertical line (SVG 2 §8.10).
    func resolveFallback(_ paint: DOM.Fill, bounds: LayerTree.Rect? = nil) -> DOM.Fill {
        guard case .urlWithFallback(let url, let color) = paint else { return paint }
        guard let id = url.fragmentID else { return .color(color) }
        let units: LayerTree.Gradient.Units
        if let element = definitions.patterns[id] {
            let patternUnits = makePatternChain(for: element).lazy.compactMap(\.patternUnits).first
            units = patternUnits == .userSpaceOnUse ? .userSpaceOnUse : .objectBoundingBox
        } else if let element = makeGradientElement(for: id), makeGradientPaint(for: url) != nil {
            units = Self.createUnits(from: makeGradientChain(from: element).lazy.compactMap(\.units).first)
        } else {
            return .color(color)
        }
        if units == .objectBoundingBox, let bounds, !(bounds.width > 0 && bounds.height > 0) {
            return .color(color)
        }
        return .url(url)
    }

    func makeGradientElement(for id: String) -> GradientElement? {
        if let element = definitions.linearGradients[id] {
            return .linear(element)
        } else if let element = definitions.radialGradients[id] {
            return .radial(element)
        }
        return nil
    }

    func makeFillAttributes(with state: State, bounds: LayerTree.Rect? = nil) -> LayerTree.FillAttributes {
        var state = state
        state.fill = resolveFallback(state.fill, bounds: bounds)
        let fill = LayerTree.Color
            .create(from: state.fill.makeColor(), current: state.color)
            .withAlpha(state.fillOpacity).maybeNone()

        if case .url(let patternId) = state.fill,
            let id = patternId.fragmentID, let element = definitions.patterns[id]
        {
            let pattern = makePattern(for: element, bounds: bounds)
            return LayerTree.FillAttributes(pattern: pattern, rule: state.fillRule, opacity: state.fillOpacity)
        } else if case .url(let gradientId) = state.fill,
            let paint = makeGradientPaint(for: gradientId)
        {
            switch paint {
            case .linear(let gradient):
                return LayerTree.FillAttributes(linear: gradient, rule: state.fillRule, opacity: state.fillOpacity)
            case .radial(let gradient):
                return LayerTree.FillAttributes(radial: gradient, rule: state.fillRule, opacity: state.fillOpacity)
            case .color(let color):
                return LayerTree.FillAttributes(
                    color: color.withAlpha(state.fillOpacity).maybeNone(),
                    rule: state.fillRule
                )
            }
        } else {
            return LayerTree.FillAttributes(color: fill, rule: state.fillRule)
        }
    }

    /// What a gradient paints: the gradient itself, or a solid colour when it has a single stop.
    enum GradientPaint {
        case linear(LayerTree.LinearGradient)
        case radial(LayerTree.RadialGradient)
        case color(LayerTree.Color)
    }

    /// nil for a missing gradient, an invalid radius or a gradient without stops.
    func makeGradientPaint(for gradientId: URL) -> GradientPaint? {
        guard let id = gradientId.fragmentID else { return nil }
        if let element = definitions.linearGradients[id] {
            let stops = makeGradientStops(for: makeGradientChain(from: .linear(element)))
            if let color = singleStopColor(stops) { return .color(color) }
            return makeGradient(for: element).map(GradientPaint.linear)
        } else if let element = definitions.radialGradients[id] {
            return makeRadialPaint(for: element)
        }
        return nil
    }

    // SVG 1.1 §13.2.4: a gradient with a single stop paints the colour of that stop.
    private func singleStopColor(_ stops: [LayerTree.Gradient.Stop]) -> LayerTree.Color? {
        guard stops.count == 1, let stop = stops.first else { return nil }
        return stop.color.withMultiplyingAlpha(stop.opacity)
    }

    func makeTextAttributes(with state: State) -> LayerTree.TextAttributes {
        var state = state
        state.fill = resolveFallback(state.fill)
        let fill = LayerTree.Color
            .create(from: state.fill.makeColor(), current: state.color)
            .withAlpha(state.fillOpacity).maybeNone()

        // A list inherited by many runs incurs new work on every expansion.
        let families = Self.admitFamilies(state.fontFamily) ? state.fontFamily : []
        return LayerTree.TextAttributes(
            color: fill,
            font: families.flatMap { makeFonts(with: $0, weight: state.fontWeight, style: state.fontStyle) },
            size: state.fontSize,
            weight: state.fontWeight,
            isItalic: state.fontStyle != .normal,
            anchor: state.physicalAnchor,
            baseline: state.alignmentBaseline ?? state.textBaseline,
            direction: state.direction,
            unicodeBidi: state.unicodeBidi,
            language: state.language
        )
    }

    func makeFonts(
        with font: DOM.FontFamily,
        weight: Int = 400,
        style: DOM.FontStyle = .normal
    ) -> [LayerTree.TextAttributes.Font] {
        switch font {
        case .name(let name):
            return makeFonts(faceName: name, weight: weight, style: style)
        case .keyword(.serif):
            return [.name("Times")]
        case .keyword(.sansSerif):
            return [.name("Helvetica")]
        case .keyword(.systemUI):
            return [.systemUI]
        case .keyword(.monospace):
            return [.name("Courier")]
        case .keyword(.fantasy):
            return [.name("Papyrus")]
        case .keyword(.cursive):
            return [.name("Apple Chancery")]
        }
    }

    /// The `@font-face` fonts of a family that best match the weight and style, or the family by name
    /// when the document declares none (the renderer then picks the weight and style from the system).
    func makeFonts(
        faceName: String,
        weight: Int = 400,
        style: DOM.FontStyle = .normal
    ) -> [LayerTree.TextAttributes.Font] {
        let candidates = fontFaces.faces(for: faceName)
        guard !candidates.isEmpty else { return [.name(faceName)] }
        guard SVGResourceBudget.spend(128 * candidates.count) else { return [] }
        let faces = Self.matchFontFaces(candidates, weight: weight, style: style)
        // Stop at the first available source for each matching face. A miss may advance the
        // cascade, while a cancelled or exhausted lookup must stop the entire walk.
        var fonts: [LayerTree.TextAttributes.Font] = []
        for face in faces {
            for source in face.src {
                guard SVGResourceBudget.spend(128) else { return [] }
                guard let font = try? makeFont(for: source) else { continue }
                let synthesis = Self.makeFontSynthesis(for: face, weight: weight, style: style)
                fonts.append(synthesis.isEmpty ? font : .synthesized(font, synthesis))
                break
            }
        }

        guard !fonts.isEmpty else {
            return [.name(faceName)]
        }
        return fonts
    }

    /// CSS Fonts 4 §5.2 font matching: the faces of one family closest in style, then in weight. Every face
    /// with that style and weight is kept, so faces split by `unicode-range` still cascade together.
    static func matchFontFaces(_ faces: [DOM.FontFace], weight: Int, style: DOM.FontStyle) -> [DOM.FontFace] {
        let stylePreference: [DOM.FontStyle]
        switch style {
        case .normal: stylePreference = [.normal, .oblique, .italic]
        case .italic: stylePreference = [.italic, .oblique, .normal]
        case .oblique: stylePreference = [.oblique, .italic, .normal]
        }
        guard let bestStyle = stylePreference.first(where: { s in faces.contains { $0.style == s } }) else {
            return []
        }
        let candidates = faces.filter { $0.style == bestStyle }
        func rank(_ range: ClosedRange<Int>) -> (Int, Int) { fontWeightRank(range, for: weight) }
        guard let best = candidates.map({ rank($0.weight) }).min(by: { $0 < $1 }) else { return [] }
        return candidates.filter { rank($0.weight) == best }
    }

    /// How well a face of `weights` matches the desired `weight` in CSS Fonts 4 §5.2 step 4; lower
    /// is better: (tier, distance), where the tier orders the directions searched. Between 400 and
    /// 500, heavier faces up to 500 come first, then lighter, then heavier; below 400 lighter first;
    /// above 500 heavier first.
    static func fontWeightRank(_ weights: ClosedRange<Int>, for weight: Int) -> (Int, Int) {
        if weights.contains(weight) { return (0, 0) }
        let below = weights.upperBound < weight
        let distance = below ? weight - weights.upperBound : weights.lowerBound - weight
        switch weight {
        case 400...500:
            if !below && weights.lowerBound <= 500 { return (1, distance) }
            return below ? (2, distance) : (3, distance)
        case ..<400:
            return below ? (1, distance) : (2, distance)
        default:
            return below ? (2, distance) : (1, distance)
        }
    }

    /// The bold and oblique an `@font-face` face needs synthesized, from its declared `font-weight` and
    /// `font-style` (not the font file's own): bold when 600 or heavier is asked for and the face is
    /// lighter, oblique when italic or oblique is asked for and the face is normal.
    static func makeFontSynthesis(for face: DOM.FontFace, weight: Int, style: DOM.FontStyle) -> LayerTree.FontSynthesis
    {
        LayerTree.FontSynthesis(
            weight: weight,
            isItalic: style != .normal,
            faceWeight: min(max(weight, face.weight.lowerBound), face.weight.upperBound),
            faceIsItalic: face.style != .normal
        )
    }

    func makeFont(for source: DOM.FontFace.Source) throws -> LayerTree.TextAttributes.Font {
        switch source {
        case .local(let name):
            try SVGResourceBudget.charge(.work, name.utf8.count)
            // CSS Fonts 4 §4.3.2: an installed face by full name or PostScript name; when it is not
            // installed this source fails and the next one in `src` is tried
            #if canImport(CoreText)
            guard let postScriptName = CGProvider.installedFontPostScriptName(name) else {
                throw LayerTree.Error.invalid("font not installed: \(name)")
            }
            return .postScript(postScriptName)
            #else
            return .postScript(name)
            #endif
        case let .url(url: url, format: format):
            // SwiftDraw fork change. Data fonts are private to this document. Keep successes and failures
            // so a long text with many runs never repeatedly decodes the same source.
            if let cached = active.embeddedFonts[source] { return try cached.get() }
            let result = Result { try Self.decodeEmbeddedFont(url: url, format: format) }
            active.embeddedFonts[source] = result
            return try result.get()
        }
    }

    private static func decodeEmbeddedFont(url: URL, format: String?) throws -> LayerTree.TextAttributes.Font {
        guard let (mime, data) = url.decodedData else {
            throw LayerTree.Error.invalid("unavailable embedded font")
        }
        func reserve(_ bytes: Int) throws {
            try SVGResourceBudget.charge(.fontBytes, bytes)
        }

        // Always process compressed headers here. A mislabeled font must not reach the platform's
        // font reader as a nominally small uncompressed sfnt file.
        let format = format?.lowercased()
        if data.starts(with: "wOFF".utf8) || mime == "font/woff" || format == "woff" {
            #if canImport(Compression)
            return try .truetype(WOFFDecoder.decodeWOFF(data, reservingBytes: reserve))
            #else
            throw LayerTree.Error.invalid("unsupported WOFF font")
            #endif
        }
        if data.starts(with: "wOF2".utf8) || mime == "font/woff2" || format == "woff2" {
            #if canImport(Compression)
            return try .truetype(WOFFDecoder.decodeWOFF2(data, reservingBytes: reserve))
            #else
            throw LayerTree.Error.invalid("unsupported WOFF2 font")
            #endif
        }
        guard
            ["font/truetype", "font/ttf", "font/opentype", "font/otf"].contains(mime)
                || format == "truetype" || format == "opentype"
        else { throw LayerTree.Error.invalid("unsupported embedded font") }
        try reserve(data.count)
        return .truetype(data)
    }

    func makePattern(for element: DOM.Pattern, bounds: LayerTree.Rect? = nil) -> LayerTree.Pattern {
        // SVG 1.1 §13.3: attributes not set on this element, and its children when it has none,
        // are inherited along the xlink:href chain.
        let chain = makePatternChain(for: element)
        func inherited<T>(_ value: (DOM.Pattern) -> T?) -> T? {
            chain.lazy.compactMap(value).first
        }

        let units: LayerTree.PatternUnits =
            inherited(\.patternUnits) == .userSpaceOnUse ? .userSpaceOnUse : .objectBoundingBox

        // Percentages are fractions of the bounding box under objectBoundingBox, and of the
        // viewport (in user units) under userSpaceOnUse: as in WebKit, the viewport the
        // referenced pattern is defined in, also for values it inherits.
        let viewport = userSpaceViewport(element.viewport)
        func geometry(
            _ key: String,
            _ value: (DOM.Pattern) -> DOM.Coordinate?,
            viewport length: LayerTree.Float
        ) -> LayerTree.Float {
            guard let source = chain.first(where: { value($0) != nil }),
                let coordinate = value(source)
            else { return 0 }
            if units == .userSpaceOnUse && source.percentageAttributes.contains(key) {
                return coordinate * length
            }
            return coordinate
        }

        let frame = LayerTree.Rect(
            x: geometry("x", \.x, viewport: viewport.width),
            y: geometry("y", \.y, viewport: viewport.height),
            width: geometry("width", \.width, viewport: viewport.width),
            height: geometry("height", \.height, viewport: viewport.height)
        )
        let contentUnits: LayerTree.PatternUnits =
            inherited(\.patternContentUnits) == .objectBoundingBox ? .objectBoundingBox : .userSpaceOnUse
        let pattern = LayerTree.Pattern(frame: frame, contentUnits: contentUnits, units: units)
        if let viewBox = inherited(\.viewBox) {
            pattern.viewBox = LayerTree.Rect(x: viewBox.x, y: viewBox.y, width: viewBox.width, height: viewBox.height)
        }
        pattern.preserveAspectRatio = inherited(\.preserveAspectRatio) ?? .default
        // transform-origin belongs to the pattern whose patternTransform applies
        let transformSource = chain.first { $0.patternTransform != nil }
        pattern.transform = Self.createTransforms(
            from: transformSource?.patternTransform ?? [],
            origin: transformSource?.transformOrigin,
            viewport: viewport
        ).toMatrix()
        // A disabled paint server must not expand references or report missing descendants.
        guard pattern.hasValidGeometry, !pattern.needsBounds || bounds?.isEmpty != true else { return pattern }
        let template = chain.first(where: { !$0.childElements.isEmpty })
        // the contents inherit from the pattern's ancestors, not from the element it fills
        let state = makeInheritedState(from: template?.ancestors ?? [])
        // A pattern reached again inside itself paints nothing
        building(element.id, cycle: ()) {
            buildingContents {
                for child in template?.childElements ?? [] {
                    guard SVGResourceBudget.spend() else { break }
                    pattern.contents.append(.layer(makeLayer(from: child, inheriting: state, asChild: true)))
                }
            }
        }
        return pattern
    }

    /// The pattern followed by the patterns it references through href; a cycle or a reference
    /// that is not a pattern ends the chain.
    func makePatternChain(for element: DOM.Pattern) -> [DOM.Pattern] {
        var chain = [element]
        var visited: Set<String> = [element.id]
        var current = element
        while let id = current.href?.fragmentID,
            !visited.contains(id),
            let next = definitions.patterns[id]
        {
            guard SVGResourceBudget.consume(.references, 1) else { break }
            visited.insert(id)
            chain.append(next)
            current = next
        }
        return chain
    }

    func makeGradient(for element: DOM.LinearGradient) -> LayerTree.LinearGradient? {
        let chain = makeGradientChain(from: .linear(element))
        let stops = makeGradientStops(for: chain)
        guard stops.count > 1 else {
            return nil
        }

        let units = Self.createUnits(from: chain.lazy.compactMap(\.units).first)
        // as in WebKit, percentages resolve in the viewport the referenced gradient is defined in,
        // also for values it inherits
        let geometry = GradientGeometry(
            chain: chain.compactMap(\.linear),
            percentageAttributes: \.percentageAttributes,
            units: units,
            viewport: userSpaceViewport(element.viewport)
        )

        // SVG 1.1 §13.2.2: x1, y1, y2 default to 0% and x2 to 100%
        var gradient = LayerTree.LinearGradient(
            gradient: .init(stops: stops),
            start: Point(geometry.x("x1", \.x1) ?? geometry.width(0), geometry.y("y1", \.y1) ?? geometry.height(0)),
            end: Point(geometry.x("x2", \.x2) ?? geometry.width(1), geometry.y("y2", \.y2) ?? geometry.height(0))
        )

        gradient.units = units
        gradient.transform = makeGradientTransform(for: chain, viewport: geometry.viewport)
        gradient.gradient.interpolation = Self.createInterpolation(from: element.colorInterpolation)
        gradient.spread = Self.createSpread(from: chain.lazy.compactMap(\.spreadMethod).first)
        return gradient
    }

    func makeGradient(for element: DOM.RadialGradient) -> LayerTree.RadialGradient? {
        guard case .radial(let gradient) = makeRadialPaint(for: element) else { return nil }
        return gradient
    }

    // SwiftDraw fork change. Validate the effective radius after template resolution and before the
    // single-stop shortcut. A corrected or linear gradient can still use an invalid template's stops.
    private func makeRadialPaint(for element: DOM.RadialGradient) -> GradientPaint? {
        let chain = makeGradientChain(from: .radial(element))
        let stops = makeGradientStops(for: chain)
        guard !stops.isEmpty else { return nil }

        let units = Self.createUnits(from: chain.lazy.compactMap(\.units).first)
        // as in WebKit, percentages resolve in the viewport the referenced gradient is defined in,
        // also for values it inherits
        let geometry = GradientGeometry(
            chain: chain.compactMap(\.radial),
            percentageAttributes: \.percentageAttributes,
            units: units,
            viewport: userSpaceViewport(element.viewport)
        )

        // SVG 1.1 §13.2.3: cx, cy, r default to 50%; fx, fy to cx, cy; fr (SVG 2) to 0%
        let endRadius = geometry.length("r", \.r) ?? geometry.diagonal(0.5)
        guard endRadius.isFinite, endRadius >= 0 else { return nil }
        if let color = singleStopColor(stops) { return .color(color) }

        let cx = geometry.x("cx", \.cx) ?? geometry.width(0.5)
        let cy = geometry.y("cy", \.cy) ?? geometry.height(0.5)
        var gradient = LayerTree.RadialGradient(
            gradient: .init(stops: stops),
            center: LayerTree.Point(geometry.x("fx", \.fx) ?? cx, geometry.y("fy", \.fy) ?? cy),
            radius: geometry.length("fr", \.fr) ?? geometry.diagonal(0),
            endCenter: LayerTree.Point(cx, cy),
            endRadius: endRadius
        )
        gradient.units = units
        gradient.transform = makeGradientTransform(for: chain, viewport: geometry.viewport)
        gradient.gradient.interpolation = Self.createInterpolation(from: element.colorInterpolation)
        return .radial(gradient)
    }

    /// The gradientTransform of a chain, from the first gradient that has one, around that gradient's `transform-origin`.
    func makeGradientTransform(for chain: [GradientElement], viewport: LayerTree.Size) -> [LayerTree.Transform] {
        let source = chain.first { $0.hasTransform || !$0.transform.isEmpty }
        return Self.createTransforms(from: source?.transform ?? [], origin: source?.transformOrigin, viewport: viewport)
    }

    /// The viewport that percentages resolve against in user space: the one a paint server was
    /// defined in, or the root's when that is unknown.
    func userSpaceViewport(_ viewport: SwiftDrawDOM.XMLParser.Viewport?) -> LayerTree.Size {
        if let viewport {
            return LayerTree.Size(LayerTree.Float(viewport.width), LayerTree.Float(viewport.height))
        }
        return svg.viewBox.map { LayerTree.Size($0.width, $0.height) }
            ?? LayerTree.Size(LayerTree.Float(svg.width), LayerTree.Float(svg.height))
    }

    /// Resolves gradient geometry inherited along an href chain. Under objectBoundingBox the
    /// stored values (percentages as fractions) are used as is; under userSpaceOnUse a
    /// percentage, or a default written as one, is a fraction of the viewport: its width for x,
    /// height for y and normalised diagonal for other lengths (SVG 1.1 §7.10).
    struct GradientGeometry<Element> {
        var chain: [Element]
        var percentageAttributes: (Element) -> Set<String>
        var units: LayerTree.Gradient.Units
        var viewport: LayerTree.Size

        func x(_ key: String, _ value: (Element) -> DOM.Coordinate?) -> LayerTree.Float? {
            resolve(key, value, against: viewport.width)
        }

        func y(_ key: String, _ value: (Element) -> DOM.Coordinate?) -> LayerTree.Float? {
            resolve(key, value, against: viewport.height)
        }

        func length(_ key: String, _ value: (Element) -> DOM.Coordinate?) -> LayerTree.Float? {
            resolve(key, value, against: viewport.normalizedDiagonal)
        }

        func width(_ fraction: LayerTree.Float) -> LayerTree.Float { scale(fraction, by: viewport.width) }
        func height(_ fraction: LayerTree.Float) -> LayerTree.Float { scale(fraction, by: viewport.height) }
        func diagonal(_ fraction: LayerTree.Float) -> LayerTree.Float {
            scale(fraction, by: viewport.normalizedDiagonal)
        }

        private func scale(_ fraction: LayerTree.Float, by length: LayerTree.Float) -> LayerTree.Float {
            units == .userSpaceOnUse ? fraction * length : fraction
        }

        private func resolve(
            _ key: String,
            _ value: (Element) -> DOM.Coordinate?,
            against length: LayerTree.Float
        ) -> LayerTree.Float? {
            guard let source = chain.first(where: { value($0) != nil }),
                let coordinate = value(source)
            else { return nil }
            let isPercentage = percentageAttributes(source).contains(key)
            return isPercentage ? scale(LayerTree.Float(coordinate), by: length) : LayerTree.Float(coordinate)
        }
    }

    enum GradientElement {
        case linear(DOM.LinearGradient)
        case radial(DOM.RadialGradient)

        var linear: DOM.LinearGradient? {
            guard case let .linear(element) = self else { return nil }
            return element
        }

        var radial: DOM.RadialGradient? {
            guard case let .radial(element) = self else { return nil }
            return element
        }

        var id: String {
            switch self {
            case let .linear(element): return element.id
            case let .radial(element): return element.id
            }
        }

        var href: URL? {
            switch self {
            case let .linear(element): return element.href
            case let .radial(element): return element.href
            }
        }

        var units: DOM.LinearGradient.Units? {
            switch self {
            case let .linear(element): return element.gradientUnits
            case let .radial(element): return element.gradientUnits
            }
        }

        var transform: [DOM.Transform] {
            switch self {
            case let .linear(element): return element.gradientTransform
            case let .radial(element): return element.gradientTransform
            }
        }

        var hasTransform: Bool {
            switch self {
            case let .linear(element): return element.hasGradientTransform
            case let .radial(element): return element.hasGradientTransform
            }
        }

        var transformOrigin: DOM.TransformOrigin? {
            switch self {
            case let .linear(element): return element.transformOrigin
            case let .radial(element): return element.transformOrigin
            }
        }

        var spreadMethod: DOM.LinearGradient.SpreadMethod? {
            switch self {
            case let .linear(element): return element.spreadMethod
            case let .radial(element): return element.spreadMethod
            }
        }
    }

    // SVG 1.1 §13.2.2 / §13.2.3: attributes and stops not specified on a gradient are
    // inherited through xlink:href from gradients of either kind; geometry only from the same kind.
    func makeGradientChain(from element: GradientElement) -> [GradientElement] {
        var chain = [element]
        var visited: Set<String> = [element.id]
        var next = element.href?.fragmentID
        while let id = next, visited.insert(id).inserted {
            guard SVGResourceBudget.consume(.references, 1) else { break }
            if let linear = definitions.linearGradients[id] {
                chain.append(.linear(linear))
            } else if let radial = definitions.radialGradients[id] {
                chain.append(.radial(radial))
            } else {
                break
            }
            next = chain.last?.href?.fragmentID
        }
        return chain
    }

    func makeGradientStops(for chain: [GradientElement]) -> [LayerTree.Gradient.Stop] {
        for element in chain {
            let stops: [LayerTree.Gradient.Stop]
            switch element {
            case let .linear(element): stops = makeGradientStops(for: element)
            case let .radial(element): stops = makeGradientStops(for: element)
            }
            if !stops.isEmpty {
                return Self.makeMonotonic(stops)
            }
        }
        return []
    }

    /// SVG 1.1 §13.2.4: offsets are clamped to 0...1, and an offset less than any before it
    /// takes the largest offset before it.
    /// Where three or more stops share an offset only the first and last can be seen: the colour
    /// changes from one to the other there, so the ones between are dropped. A pair at 0 keeps the
    /// first colour for the padding before the gradient, as WebKit and resvg do, so the second is
    /// moved just after 0 (CoreGraphics pads with the last stop at 0).
    static func makeMonotonic(_ stops: [LayerTree.Gradient.Stop]) -> [LayerTree.Gradient.Stop] {
        var previous: LayerTree.Float = 0
        let clamped = stops.map {
            var stop = $0
            stop.offset = max(previous, min(1, stop.offset.isFinite ? stop.offset : 0))
            previous = stop.offset
            return stop
        }

        var result = [LayerTree.Gradient.Stop]()
        for (index, stop) in clamped.enumerated() {
            let isBetween =
                index > 0 && index < clamped.count - 1 && clamped[index - 1].offset == stop.offset
                && clamped[index + 1].offset == stop.offset
            if !isBetween {
                result.append(stop)
            }
        }
        if result.count > 1, result[0].offset == 0, result[1].offset == 0 {
            let next = result.count > 2 ? result[2].offset : 1
            result[1].offset = min(minimumStopOffset, next)
        }
        return result
    }

    /// The offset a second stop at 0 is moved to: small enough not to be seen.
    static var minimumStopOffset: LayerTree.Float { 1e-5 }

    /// The `color-interpolation` in effect on a `<mask>`: its own, or inherited from its ancestors.
    func makeColorInterpolation(for mask: DOM.Mask) -> DOM.ColorInterpolation? {
        (mask.ancestors + [mask]).lazy.reversed()
            .compactMap { DOM.presentationAttributes(for: $0, styles: self.svg.styles).colorInterpolation }
            .first
    }

    static func createInterpolation(from interpolation: DOM.ColorInterpolation?) -> LayerTree.Gradient.Interpolation {
        interpolation == .linearRGB ? .linearRGB : .sRGB
    }

    func makeGradientStops(for element: DOM.LinearGradient) -> [LayerTree.Gradient.Stop] {
        guard SVGResourceBudget.spend(8 * element.stops.count) else { return [] }
        return element.stops.map {
            LayerTree.Gradient.Stop(
                offset: $0.offset,
                color: LayerTree.Color.create(from: $0.color, current: .none),
                opacity: $0.opacity
            )
        }
    }

    func makeGradientStops(for element: DOM.RadialGradient) -> [LayerTree.Gradient.Stop] {
        guard SVGResourceBudget.spend(8 * element.stops.count) else { return [] }
        return element.stops.map {
            LayerTree.Gradient.Stop(
                offset: $0.offset,
                color: LayerTree.Color.create(from: $0.color, current: .none),
                opacity: $0.opacity
            )
        }
    }

    // SwiftDraw fork change. Keep all coordinates finite for drawing. A text run
    // that inherits an unrepresentable length must still report missing content.
    struct TextOverflow: OptionSet, Sendable {
        let rawValue: UInt8
        static let font = Self(rawValue: 1)
        static let letter = Self(rawValue: 2)
        static let word = Self(rawValue: 4)
        static let shift = Self(rawValue: 8)
    }

    //current state of the render tree, updated as builder traverses child nodes
    struct State {
        // SwiftDraw fork change. A marker's style still comes from its definition.
        var paintContext: PaintContext?
        var fillSource: PaintContext?
        var strokeSource: PaintContext?
        var opacity: DOM.Float
        // Opacity is applied per group. Keep its geometry even when it contributes no visible paint.
        var fullyTransparent = false

        var display: DOM.DisplayMode
        var visibility: DOM.Visibility
        var color: DOM.Color

        var stroke: DOM.Fill
        var strokeWidth: DOM.Float
        var strokeOpacity: DOM.Float
        var strokeLineCap: DOM.LineCap
        var strokeLineJoin: DOM.LineJoin
        var strokeLineMiterLimit: DOM.Float
        var strokeDashArray: [DOM.DashLength]
        var strokeDashOffset: DOM.DashLength

        var fill: DOM.Fill
        var fillOpacity: DOM.Float
        var fillRule: DOM.FillRule

        var fontFamily: [DOM.FontFamily]
        var metrics = DOM.FontMetrics()
        var fontSize: DOM.Float { metrics.size }
        var textOverflow: TextOverflow = []
        /// The numeric weight, with `bolder` and `lighter` already resolved
        var fontWeight: Int
        var fontStyle: DOM.FontStyle
        var textAnchor: DOM.TextAnchor
        var decorationLines: DOM.TextDecoration = []
        var decorationPaints = [State]()
        var writingMode: DOM.WritingMode = .horizontal
        var textOrientation: DOM.TextOrientation = .mixed
        var language: String?
        var direction: DOM.TextDirection = .ltr
        var unicodeBidi: DOM.UnicodeBidi = .normal

        /// SVG 2 §11.8.2. Resolve the inherited logical anchor after each element's direction has cascaded.
        var physicalAnchor: DOM.TextAnchor {
            guard direction == .rtl, writingMode == .horizontal || textOrientation != .upright else {
                return textAnchor
            }
            switch textAnchor {
            case .start: return .end
            case .end: return .start
            case .middle: return .middle
            }
        }
        /// `dominant-baseline`, inherited
        var textBaseline: DOM.TextBaseline
        /// `alignment-baseline` of the element itself (not inherited); nil uses `textBaseline`
        var alignmentBaseline: DOM.TextBaseline?
        /// `baseline-shift` of the element itself, for a child's `inherit`
        var baselineShift: DOM.BaselineShift?
        /// the `baseline-shift` of the text content element and each of its text content ancestors,
        /// outermost first, with the font-size each was declared at: they add up
        var baselineShifts: [BaselineShiftEntry] = []
        /// CSS `letter-spacing` and `word-spacing`, computed: inherited as absolute lengths
        var letterSpacing: DOM.Float
        var wordSpacing: DOM.Float

        var markerStart: DOM.URL?
        var markerMid: DOM.URL?
        var markerEnd: DOM.URL?
        var paintOrder: DOM.PaintOrder
        var shapeRendering: DOM.ShapeRendering = .auto

        /// Transparent labels can still size an enclosing filter. Layout and resource checks
        /// continue, but a missing label in this instance cannot remove any visible paint.
        func reportMissingLabel(_ message: @autoclosure () -> String) {
            if !fullyTransparent { LogSink.missingContent(message()) }
        }

        init() {
            //default root SVG element state
            self.opacity = 1.0
            self.display = .inline
            self.visibility = .visible
            self.color = .keyword(.black)

            self.stroke = .color(.none)
            self.strokeWidth = 1.0
            self.strokeOpacity = 1.0
            self.strokeLineCap = .butt
            self.strokeLineJoin = .miter
            self.strokeLineMiterLimit = 4.0
            self.strokeDashArray = []
            self.strokeDashOffset = .absolute(0)

            self.fill = .color(.keyword(.black))
            self.fillOpacity = 1.0
            self.fillRule = .nonzero
            self.textAnchor = .start
            self.letterSpacing = 0
            self.wordSpacing = 0
            self.textBaseline = .auto

            self.fontFamily = [.keyword(.serif)]
            self.fontWeight = 400
            self.fontStyle = .normal
            self.paintOrder = .normal
        }
    }

    struct BaselineShiftEntry {
        var shift: DOM.BaselineShift
        var fontSize: DOM.Float
    }

    func createState(for element: DOM.GraphicsElement, inheriting existing: State) -> State {
        var state = createReferencedState(for: element, inheriting: existing)
        // Follow painted instances only. The original ancestors of a referenced definition
        // can supply inherited properties, but their group opacity does not affect this instance.
        state.fullyTransparent = existing.fullyTransparent || state.opacity == 0
        // recursive references to patterns and markers are dropped (see makeInvalidReferences)
        if !invalidReferences.isEmpty {
            if isInvalid(element, .fill) {
                state.fill = .color(.none)
                state.fillSource = nil
            }
            if isInvalid(element, .stroke) {
                state.stroke = .color(.none)
                state.strokeSource = nil
            }
            if isInvalid(element, .markerStart) { state.markerStart = nil }
            if isInvalid(element, .markerMid) { state.markerMid = nil }
            if isInvalid(element, .markerEnd) { state.markerEnd = nil }
        }
        // Capture paint only after invalid references have been excluded. A declaration on
        // an enclosing group gets its paint from the first text element in that subtree.
        if !state.decorationLines.isEmpty,
            element is DOM.Text || element is DOM.TextSpan || element is DOM.TextPath
        {
            state.captureDecorationPaint()
        }
        return state
    }

    static func createState(
        for attributes: DOM.PresentationAttributes,
        inheriting existing: State,
        viewportDiagonal: LayerTree.Float,
        document: DOM.DocumentLengths,
        isRoot: Bool = false
    ) -> State {
        var state = State()
        // Resolve the outermost element once. In a descendant, a unitless
        // line-height follows a newly computed font size.
        state.metrics =
            isRoot
            ? document.root
            : existing.metrics.applying(
                size: attributes.fontSize,
                lineHeight: attributes.lineHeight,
                in: document
            )
        state.textOverflow = existing.textOverflow
        if state.metrics.sizeOverflow {
            state.textOverflow.insert(.font)
        } else {
            state.textOverflow.remove(.font)
        }
        // an `em` is computed where it is declared and inherited as an absolute length (CSS Values 4 §6.1)
        func computed(_ length: DOM.DashLength) -> DOM.DashLength? {
            switch length {
            case .em, .document:
                return resolve(length, font: state.metrics, viewportDiagonal: viewportDiagonal, document: document)
                    .map(DOM.DashLength.absolute)
            default: return length
            }
        }

        state.opacity = attributes.opacity ?? 1.0
        state.display = attributes.display ?? existing.display
        state.visibility = attributes.visibility ?? existing.visibility
        // CSS Color 4: `color: currentColor` is the inherited `color`
        if let color = attributes.color, color != .currentColor {
            state.color = color
        } else {
            state.color = existing.color
        }

        state.paintContext = existing.paintContext
        (state.stroke, state.strokeSource) = existing.paint(
            attributes.stroke,
            inheriting: existing.stroke,
            from: existing.strokeSource
        )
        state.strokeWidth =
            attributes.strokeWidth.flatMap {
                resolve($0, font: state.metrics, viewportDiagonal: viewportDiagonal, document: document)
            } ?? existing.strokeWidth
        state.strokeOpacity = attributes.strokeOpacity ?? existing.strokeOpacity
        state.strokeLineCap = attributes.strokeLineCap ?? existing.strokeLineCap
        state.strokeLineJoin = attributes.strokeLineJoin ?? existing.strokeLineJoin
        // SwiftDraw fork change. SVG 2 accepts any nonnegative miter limit. The shortest
        // possible miter ratio is 1, so lower values bevel the same joins at the native minimum.
        state.strokeLineMiterLimit = max(1, attributes.strokeMiterLimit ?? existing.strokeLineMiterLimit)
        // A rule or a referenced group can recompute the same lengths thousands of times,
        // even without a visible stroke. Inherited lengths already carry absolute em values.
        if let dashes = attributes.strokeDashArray {
            guard SVGResourceBudget.spend(dashes.count) else { return State() }
            let resolved = dashes.compactMap(computed)
            state.strokeDashArray = resolved.count == dashes.count ? resolved : existing.strokeDashArray
        } else {
            state.strokeDashArray = existing.strokeDashArray
        }
        state.strokeDashOffset = attributes.strokeDashOffset.flatMap(computed) ?? existing.strokeDashOffset

        (state.fill, state.fillSource) = existing.paint(
            attributes.fill,
            inheriting: existing.fill,
            from: existing.fillSource
        )
        state.fillOpacity = attributes.fillOpacity ?? existing.fillOpacity
        state.fillRule = attributes.fillRule ?? existing.fillRule

        state.fontFamily = attributes.fontFamily ?? existing.fontFamily
        state.fontWeight = attributes.fontWeight?.resolved(inheriting: existing.fontWeight) ?? existing.fontWeight
        state.fontStyle = attributes.fontStyle ?? existing.fontStyle
        state.textAnchor = attributes.textAnchor ?? existing.textAnchor
        state.decorationLines = existing.decorationLines.union(attributes.textDecoration ?? [])
        state.decorationPaints = existing.decorationPaints
        state.writingMode = attributes.writingMode ?? existing.writingMode
        state.textOrientation = attributes.textOrientation ?? existing.textOrientation
        let language = attributes.language ?? existing.language
        state.language = language?.isEmpty == true ? nil : language
        state.direction = attributes.direction ?? existing.direction
        state.unicodeBidi = attributes.unicodeBidi ?? .normal
        state.textBaseline = attributes.dominantBaseline.flatMap { $0 == .inherit ? nil : $0 } ?? existing.textBaseline
        switch attributes.alignmentBaseline {
        case .auto?, nil: state.alignmentBaseline = nil
        case .inherit?: state.alignmentBaseline = existing.alignmentBaseline
        case let baseline?: state.alignmentBaseline = baseline
        }
        state.baselineShift = attributes.baselineShift == .inherit ? existing.baselineShift : attributes.baselineShift
        if case .length(let length) = state.baselineShift, case .document = length {
            state.baselineShift = computed(length).map(DOM.BaselineShift.length)
            if state.baselineShift == nil { state.textOverflow.insert(.shift) }
        }
        state.baselineShifts = existing.baselineShifts
        // `em` is of the element's computed font-size; the parser resolves percentages of the viewport
        func spacing(_ length: DOM.DashLength?, _ property: TextOverflow, inheriting prior: DOM.Float) -> DOM.Float {
            guard let length else { return prior }
            let size = state.fontSize
            guard let value = resolve(length, font: state.metrics, viewportDiagonal: size, document: document) else {
                state.textOverflow.insert(property)
                return prior
            }
            state.textOverflow.remove(property)
            return value
        }
        state.letterSpacing = spacing(attributes.letterSpacing, .letter, inheriting: existing.letterSpacing)
        state.wordSpacing = spacing(attributes.wordSpacing, .word, inheriting: existing.wordSpacing)

        state.markerStart = attributes.markerStart ?? existing.markerStart
        state.markerMid = attributes.markerMid ?? existing.markerMid
        state.markerEnd = attributes.markerEnd ?? existing.markerEnd
        state.paintOrder = attributes.paintOrder ?? existing.paintOrder
        state.shapeRendering = existing.shapeRendering
        if let hint = attributes.shapeRendering, hint != .inherit {
            state.shapeRendering = hint
        }

        return state
    }
}

extension LayerTree.Builder {
    static func createTransform(for dom: DOM.Transform) -> [LayerTree.Transform] {
        switch dom {
        case let .matrix(a, b, c, d, e, f):
            let matrix = LayerTree.Transform.Matrix(
                a: Float(a),
                b: Float(b),
                c: Float(c),
                d: Float(d),
                tx: Float(e),
                ty: Float(f)
            )
            return [.matrix(matrix)]

        case let .translate(tx, ty):
            return [.translate(tx: Float(tx), ty: Float(ty))]

        case let .scale(sx, sy):
            return [.scale(sx: Float(sx), sy: Float(sy))]

        case .rotate(let angle):
            let radians = Float(angle) * Float.pi / 180.0
            return [.rotate(radians: radians)]

        case let .rotatePoint(angle, cx, cy):
            let radians = Float(angle) * Float.pi / 180.0
            let t1 = LayerTree.Transform.translate(tx: cx, ty: cy)
            let t2 = LayerTree.Transform.rotate(radians: radians)
            let t3 = LayerTree.Transform.translate(tx: -cx, ty: -cy)
            return [t1, t2, t3]

        case let .skewX(angle):
            let radians = Float(angle) * Float.pi / 180.0
            return [.skewX(angle: radians)]
        case let .skewY(angle):
            let radians = Float(angle) * Float.pi / 180.0
            return [.skewY(angle: radians)]
        }
    }

    static func createUnits(from units: DOM.LinearGradient.Units?) -> LayerTree.Gradient.Units {
        guard let units = units else {
            return .objectBoundingBox
        }
        switch units {
        case .objectBoundingBox:
            return .objectBoundingBox
        case .userSpaceOnUse:
            return .userSpaceOnUse
        }
    }

    static func createSpread(from spread: DOM.LinearGradient.SpreadMethod?) -> LayerTree.Gradient.Spread {
        switch spread {
        case .reflect:
            return .reflect
        case .repeat:
            return .repeat
        case .pad, nil:
            return .pad
        }
    }

    static func createTransforms(from transforms: [DOM.Transform]) -> [LayerTree.Transform] {
        guard !transforms.isEmpty, SVGResourceBudget.spend(8 * transforms.count) else { return [] }
        return transforms.flatMap { createTransform(for: $0) }
    }

    /// A transform applied around its `transform-origin`: `translate(o) · transform · translate(-o)`
    /// (CSS Transforms 1 §6). Percentages and keywords resolve against `viewport`: SVG elements
    /// default to `transform-box: view-box`, as in resvg.
    static func createTransforms(
        from transforms: [DOM.Transform],
        origin: DOM.TransformOrigin?,
        viewport: LayerTree.Size
    ) -> [LayerTree.Transform] {
        let transform = createTransforms(from: transforms)
        guard !transform.isEmpty, let origin else { return transform }
        let x = origin.x.resolved(against: viewport.width)
        let y = origin.y.resolved(against: viewport.height)
        guard x.isFinite, y.isFinite, x != 0 || y != 0 else { return transform }
        return [.translate(tx: x, ty: y)] + transform + [.translate(tx: -x, ty: -y)]
    }

    /// The `transform` of an element's cascade around its `transform-origin`, with percentages of the root viewport.
    func createTransforms(from attributes: DOM.PresentationAttributes) -> [LayerTree.Transform] {
        Self.createTransforms(
            from: attributes.transform ?? [],
            origin: attributes.transformOrigin,
            viewport: userSpaceViewport(nil)
        )
    }
}

private extension DOM.Fill {

    func makeColor() -> DOM.Color {
        switch self {
        case .color(let c):
            return c
        case .url, .contextFill, .contextStroke:
            return .none
        case .urlWithFallback(_, let c):
            return c
        }
    }
}

private extension LayerTree.Size {
    /// √(w² + h²) / √2, the reference for lengths that are neither horizontal nor vertical (SVG 1.1 §7.10).
    var normalizedDiagonal: LayerTree.Float {
        DOM.DocumentLengths.normalizedDiagonal(width, height)
    }
}

// SwiftDraw fork change. These functions require a precisely clamped result before group opacity.
extension DOM.MixBlendMode {
    var needsBackdrop: Bool {
        switch self {
        case .blend(.colorDodge), .blend(.colorBurn), .plusLighter: return true
        default: return false
        }
    }
}
