//
//  LayerTree.Builder.Layer.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 21/11/18.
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

import SwiftDrawDOM
import Foundation

extension DOM.SVG {
    /// A use can supply a new viewport, even for a definition with zero intrinsic dimensions.
    func hasViewport(for use: DOM.Use? = nil) -> Bool {
        let width = use?.width ?? self.width
        let height = use?.height ?? self.height
        return width > 0 && height > 0 && width.isFinite && height.isFinite
    }
}

extension LayerTree.Builder {

    /// - Parameter boundingBox: the box objectBoundingBox paint servers resolve against, when it is not
    ///   the shape's own (each run of a text uses the whole text's)
    func makeShapeContents(
        from shape: LayerTree.Shape,
        with state: State,
        boundingBox: LayerTree.Rect? = nil,
        pathLength: DOM.Float? = nil,
        crispEdges: Bool = false
    ) -> LayerTree.Layer.Contents {
        let bounds = boundingBox ?? shape.bounds
        // SwiftDraw fork change. A context paint keeps the caller's geometry
        // even on a glyph outline or when the receiving shape has its own box.
        let strokeSpace = state.strokeSource?.capture()
        let fillSpace = state.fillSource?.capture()
        var stroke = makeStrokeAttributes(
            with: state,
            bounds: strokeSpace?.bounds ?? bounds,
            shape: shape,
            pathLength: pathLength
        )
        var fill = makeFillAttributes(with: state, bounds: fillSpace?.bounds ?? bounds)
        stroke.boundingBox = strokeSpace?.bounds ?? boundingBox
        fill.boundingBox = fillSpace?.bounds ?? boundingBox
        stroke.paintSpace = strokeSpace
        fill.paintSpace = fillSpace
        // Ink from two separately translucent shapes can accumulate where Quartz
        // expands both fills to the same pixel. Opacity on an enclosing group is
        // different: its children composite together before the group fades.
        if crispEdges, state.opacity >= 1, case .color(let interior) = fill.fill,
            case .color(let outline) = stroke.color
        {
            let solidOutline = outline.isOpaque && stroke.cap != .round && stroke.join == .miter
            fill.crispEdges =
                (interior == .none || interior.isOpaque)
                && (outline == .none || stroke.width == 0 || solidOutline)
        }
        return .shape(shape, stroke, fill)
    }

    // SwiftDraw fork change. A use opens a context before its descendants are built.
    // The viewport mapping and placement belong to the completed instance.
    struct UseInstance {
        let use: DOM.Use
        let target: DOM.GraphicsElement
        let viewport: LayerTree.Rect?
        let context: PaintContext

        func inheriting(_ state: State) -> State {
            var result = state
            result.paintContext = context
            return result
        }
    }

    func makeUseLayerContents(from use: DOM.Use, with state: State) throws(LayerTree.Error) -> LayerTree.Layer.Contents
    {
        guard let instance = try useInstance(for: use, with: state), beginUse(use) else { return .layer(.init()) }
        defer { endUse(use) }
        let layer = makeLayer(from: instance.target, inheriting: instance.inheriting(state))
        return .layer(place(layer, for: instance))
    }

    func useInstance(for use: DOM.Use, with state: State) throws(LayerTree.Error) -> UseInstance? {
        guard
            let id = use.href.fragmentID,
            let element = svg.firstGraphicsElement(with: id)
        else {
            throw .invalid("Unresolved or external SVG use reference")
        }

        // SVG 2 §5.6. An empty viewport disables this instance, including its dependencies.
        // Width and height have no effect on references to ordinary graphics, such as a group.
        let nested = element as? DOM.SVG
        if nested?.hasViewport(for: use) == false { return nil }
        let symbol = element as? DOM.Symbol
        let viewport = symbol.map { makeSymbolViewport(for: use, symbol: $0) }
        if let viewport, viewport.isEmpty || !viewport.width.isFinite || !viewport.height.isFinite {
            return nil
        }

        // A use that draws itself again, directly or through other uses, draws nothing (as Chrome and resvg)
        guard !isRecursive(use) else { return nil }

        // The use element's x and y are part of the coordinate system it
        // supplies to a context paint, before any transform on the target.
        let x = use.x ?? 0.0
        let y = use.y ?? 0.0
        let context = PaintContext(state, offset: .init(x, y)) { makeContextBounds(for: use, state: state) }
        return UseInstance(use: use, target: element, viewport: viewport, context: context)
    }

    func place(_ layer: LayerTree.Layer, for instance: UseInstance) -> LayerTree.Layer {
        let use = instance.use
        let placed: LayerTree.Layer
        if let symbol = instance.target as? DOM.Symbol, let viewport = instance.viewport {
            placed = makeSymbolLayer(layer, symbol: symbol, viewport: viewport)
        } else if let nested = instance.target as? DOM.SVG {
            placed = makeNestedSVGLayer(layer, svg: nested, use: use)
        } else {
            let x = use.x ?? 0
            let y = use.y ?? 0
            if x != 0 || y != 0 { layer.transform.insert(.translate(tx: x, ty: y), at: 0) }
            placed = layer
        }
        placed.paintSpace = instance.context.space
        return placed
    }

    /// Nested SVG creates a viewport. A referencing use can change its dimensions (SVG 2 §5.6).
    /// Keep both its element transform and clip-path independent of the viewport mapping.
    func makeNestedSVGLayer(_ contents: LayerTree.Layer, svg nested: DOM.SVG, use: DOM.Use? = nil) -> LayerTree.Layer {
        let width = use?.width ?? nested.width
        let height = use?.height ?? nested.height
        let attrs = DOM.presentationAttributes(for: nested, styles: svg.styles)
        var transform = contents.transform
        if let use, (use.x ?? 0) != 0 || (use.y ?? 0) != 0 {
            transform.insert(.translate(tx: use.x ?? 0, ty: use.y ?? 0), at: 0)
        }
        transform += Self.viewportTransform(of: nested, width: width, height: height)
        contents.transform = transform
        guard attrs.overflow != .visible && attrs.overflow != .auto else { return contents }

        let bounds = Self.makeViewportClip(
            viewBox: nested.viewBox,
            width: width,
            height: height,
            preserveAspectRatio: nested.preserveAspectRatio
        )
        let clip = [LayerTree.ClipShape(shape: .rect(within: bounds, radii: .zero), transform: .identity)]
        if contents.clip.isEmpty {
            contents.clip = clip
            return contents
        }
        // Sibling clip shapes are unioned. Nest layers to intersect the viewport with a clip-path.
        guard SVGResourceBudget.consume(.layers, 1) else { return LayerTree.Layer() }
        let outer = LayerTree.Layer()
        outer.transform = transform
        outer.clip = clip
        contents.transform = []
        outer.contents = [.layer(contents)]
        return outer
    }

    static func viewportTransform(
        of nested: DOM.SVG,
        width: DOM.Coordinate,
        height: DOM.Coordinate
    ) -> [LayerTree.Transform] {
        makeTransform(
            x: nested.x,
            y: nested.y,
            viewBox: nested.viewBox,
            width: width,
            height: height,
            preserveAspectRatio: nested.preserveAspectRatio
        )
    }

    /// Places the contents of a `<symbol>` in the viewport its `<use>` establishes (SVG 2 §5.6),
    /// mapped through the symbol's viewBox and preserveAspectRatio.
    private func makeSymbolLayer(
        _ contents: LayerTree.Layer,
        symbol: DOM.Symbol,
        viewport: LayerTree.Rect
    ) -> LayerTree.Layer {
        // SVG 1.1 has no transform on <symbol>; WebKit and resvg ignore it, so it is dropped here too
        contents.transform = []
        let transform = Self.makeSymbolTransform(
            symbol,
            x: viewport.x,
            y: viewport.y,
            width: viewport.width,
            height: viewport.height
        )
        var clip = [LayerTree.ClipShape]()
        if symbol.clipsToViewport {
            let bounds = Self.makeSymbolViewportClip(symbol, width: viewport.width, height: viewport.height)
            clip = [LayerTree.ClipShape(shape: .rect(within: bounds, radii: .zero), transform: .identity)]
        }

        // layer.clip applies after layer.transform, in the viewBox space of the contents.
        // The symbol's own clip-path would mix with the viewport's: keep it on an inner layer.
        guard contents.clip.isEmpty else {
            let outer = LayerTree.Layer()
            outer.transform = transform
            outer.clip = clip
            outer.contents = [.layer(contents)]
            return outer
        }
        contents.transform = transform
        contents.clip = clip
        return contents
    }

    /// The viewport a `<use>` gives a symbol (SVG 2 §5.6): positioned at the `<use>`'s x, y plus the
    /// symbol's own, sized by the `<use>`'s width and height, else the symbol's, else 100% of the
    /// viewport containing the `<use>` (the root viewport for a `<use>` built without one).
    func makeSymbolViewport(for use: DOM.Use, symbol: DOM.Symbol) -> LayerTree.Rect {
        let root = svg.viewBox.map { (width: $0.width, height: $0.height) } ?? (width: svg.width, height: svg.height)
        let enclosing = use.viewport.map { (width: $0.width, height: $0.height) } ?? root
        return LayerTree.Rect(
            x: (use.x ?? 0) + (symbol.x ?? 0),
            y: (use.y ?? 0) + (symbol.y ?? 0),
            width: use.width ?? symbol.width ?? enclosing.width,
            height: use.height ?? symbol.height ?? enclosing.height
        )
    }

    /// The viewport mapping of a symbol. With `refX` / `refY` (SVG 2) that point of the viewBox
    /// lands on x, y and the alignment of `preserveAspectRatio` no longer applies.
    static func makeSymbolTransform(
        _ symbol: DOM.Symbol,
        x: DOM.Coordinate?,
        y: DOM.Coordinate?,
        width: DOM.Coordinate,
        height: DOM.Coordinate
    ) -> [LayerTree.Transform] {
        guard symbol.refX != nil || symbol.refY != nil else {
            return makeTransform(
                x: x,
                y: y,
                viewBox: symbol.viewBox,
                width: width,
                height: height,
                preserveAspectRatio: symbol.preserveAspectRatio
            )
        }
        let fit = makeViewBoxFit(
            viewBox: symbol.viewBox,
            width: width,
            height: height,
            preserveAspectRatio: symbol.preserveAspectRatio
        )
        var transform: [LayerTree.Transform] = [.translate(tx: x ?? 0, ty: y ?? 0)]
        if fit.sx != 1 || fit.sy != 1 {
            transform.append(.scale(sx: fit.sx, sy: fit.sy))
        }
        transform.append(.translate(tx: -(symbol.refX ?? 0), ty: -(symbol.refY ?? 0)))
        return transform.filter { $0 != .translate(tx: 0, ty: 0) }
    }

    /// The viewport of a symbol in the viewBox space of its contents, where `overflow: hidden` clips.
    static func makeSymbolViewportClip(
        _ symbol: DOM.Symbol,
        width: DOM.Coordinate,
        height: DOM.Coordinate
    ) -> LayerTree.Rect {
        guard symbol.refX != nil || symbol.refY != nil else {
            return makeViewportClip(
                viewBox: symbol.viewBox,
                width: width,
                height: height,
                preserveAspectRatio: symbol.preserveAspectRatio
            )
        }
        let fit = makeViewBoxFit(
            viewBox: symbol.viewBox,
            width: width,
            height: height,
            preserveAspectRatio: symbol.preserveAspectRatio
        )
        return LayerTree.Rect(
            x: symbol.refX ?? 0,
            y: symbol.refY ?? 0,
            width: LayerTree.Float(width) / fit.sx,
            height: LayerTree.Float(height) / fit.sy
        )
    }

    /// Whether text with `state` paints more than a solid fill: a paint server fill, or any stroke.
    func needsOutlines(for state: State) -> Bool {
        if case .url = resolveFallback(state.fill) {
            return true
        }
        guard state.strokeWidth > 0 else { return false }
        switch resolveFallback(state.stroke) {
        case .url:
            return true
        case .color(let color):
            return LayerTree.Color.create(from: color, current: state.color)
                .withAlpha(state.strokeOpacity).maybeNone() != .none
        case .urlWithFallback, .contextFill, .contextStroke:
            return false
        }
    }

    static func makeImageContents(
        from image: DOM.Image,
        languages: [String] = preferredLanguages,
        depth: Int = 1,
        filtersEnabled: Bool = true,
        overflow: DOM.Overflow = .hidden,
        payload: (mimeType: String, data: Data)? = nil,
        measurements: ImageMeasurements? = nil
    ) throws -> LayerTree.Layer.Contents {
        if let w = image.width, w <= 0 { return .layer(.init()) }
        if let h = image.height, h <= 0 { return .layer(.init()) }
        // SwiftDraw fork change. Reuse the payload a document builder has already decoded.
        guard let decoded = payload ?? image.href.decodedData else {
            throw LayerTree.Error.invalid("Cannot decode image")
        }
        if decoded.mimeType == "image/svg+xml" {
            return try .layer(
                makeEmbeddedSVG(
                    decoded.data,
                    in: image,
                    languages: languages,
                    depth: depth,
                    filtersEnabled: filtersEnabled,
                    overflow: overflow,
                    measurements: measurements
                )
            )
        }
        guard var im = LayerTree.Image(mimeType: decoded.mimeType, data: decoded.data) else {
            throw LayerTree.Error.invalid("Cannot decode image")
        }

        im.origin.x = LayerTree.Float(image.x ?? 0)
        im.origin.y = LayerTree.Float(image.y ?? 0)
        im.width = image.width.map { LayerTree.Float($0) }
        im.height = image.height.map { LayerTree.Float($0) }
        im.preserveAspectRatio = image.preserveAspectRatio ?? .default

        return .image(im)
    }
}
