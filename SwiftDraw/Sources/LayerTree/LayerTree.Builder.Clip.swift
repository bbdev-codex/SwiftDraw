//
//  LayerTree.Builder.Clip.swift
//  SwiftDraw
//
//  Created by Misoservices on 8/10/26.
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

    /// What an element's `clip-path` resolves to (SVG 1.1 §14.3.5).
    enum Clip {
        /// A union of shapes sharing one clip-rule, applied with a single `setClip`.
        case shapes([LayerTree.ClipShape], LayerTree.FillRule)
        /// Geometry one clipping path cannot express (text, mixed clip-rules, a `clip-path` on the
        /// `<clipPath>` itself): drawn opaque white and applied as an alpha mask.
        case mask(LayerTree.Layer)
    }

    /// A shape or text inside a `<clipPath>`, with the transform from its own coordinates to the
    /// clip path's content coordinates and the clip-rule it resolves to.
    struct ClipMember {
        var element: DOM.GraphicsElement
        var shape: LayerTree.Shape?
        var transform: LayerTree.Transform.Matrix
        var rule: LayerTree.FillRule
        var visibility: DOM.Visibility
        /// A `clip-path` on the member itself (SVG 1.1 §14.3.5): it clips the member before the union.
        var clipID: String?
    }

    func makeClip(for element: DOM.GraphicsElement, state: State? = nil) -> Clip? {
        let attributes = DOM.presentationAttributes(for: element, styles: svg.styles)
        guard let clipID = attributes.clipPath?.fragmentID else { return nil }
        return makeClip(id: clipID, bounds: { makeBoundingBox(for: element, state: state) })
    }

    /// `bounds` is the bounding box of the referencing element, evaluated only for objectBoundingBox units.
    func makeClip(id: String, bounds: () -> LayerTree.Rect?) -> Clip? {
        // SwiftDraw fork change. Charge each clip visit, even when many shapes share its geometry.
        guard let clip = definitions.clipPaths[id],
            SVGResourceBudget.spend(),
            SVGResourceBudget.allows(.referenceDepth, activeClips.count + 1)
        else { return nil }

        // a clip path that (indirectly) clips itself is ignored; the active set is not counted
        // against the document-wide reference budget, so any number of elements may share a clip.
        // Each nested clip-path costs native stack, so nesting stops at maxReferenceDepth.
        guard activeClips.count < Self.maxReferenceDepth,
            activeClips.insert(id).inserted
        else { return nil }
        defer { activeClips.remove(id) }

        var units = LayerTree.Transform.Matrix.identity
        if clip.clipPathUnits == .objectBoundingBox {
            // the bounding box of text is unknown here: keep the element unclipped rather than lose content
            guard let bounds = bounds() else { return nil }
            // an empty bounding box clips everything away
            guard bounds.width > 0, bounds.height > 0 else { return .shapes([.empty], .nonzero) }
            units = LayerTree.Transform.Matrix(
                a: bounds.width,
                b: 0,
                c: 0,
                d: bounds.height,
                tx: bounds.x,
                ty: bounds.y
            )
        }

        // the <clipPath>'s own cascade: attributes < CSS rules < style=""
        let own = DOM.presentationAttributes(for: clip, styles: svg.styles)
        // the bounding box mapping comes first, then the <clipPath>'s transform in user units
        // (as Blink, Gecko and resvg do: clipTransform × translate(bbox) × scale(bbox)),
        // so its transform-origin is in user units too
        let space = units.concatenated(createTransforms(from: own).toMatrix())
        let rule = own.clipRule ?? .nonzero
        // `visibility` is inherited: a hidden <clipPath> hides its children unless they say `visible`
        let visibility = own.visibility ?? .visible
        // SwiftDraw fork change. Even a basic rectangle needs style resolution, a matrix
        // and retained geometry on every placement of a shared clip. Vector clips use
        // no layers, so their member lists need an independent bound before allocation.
        var members = [ClipMember]()
        for element in clip.childElements {
            guard SVGResourceBudget.spend(16) else { return nil }
            members.append(contentsOf: makeClipMembers(for: element, inheriting: rule, visibility: visibility))
        }
        let nested = own.clipPath?.fragmentID

        let shapes = members.compactMap { member -> LayerTree.ClipShape? in
            guard let shape = member.shape else { return nil }
            return LayerTree.ClipShape(shape: shape, transform: member.transform.concatenated(space))
        }
        let rules = Set(members.map(\.rule))

        if shapes.count == members.count, rules.count <= 1, nested == nil,
            members.allSatisfy({ $0.clipID == nil }), unionsClipShapes || canCombineClipShapes(shapes)
        {
            // a clip path without any shape clips everything away
            return .shapes(shapes.isEmpty ? [.empty] : shapes, rules.first ?? .nonzero)
        }

        // Account for one layer per silhouette, plus content, region and mask.
        guard SVGResourceBudget.consume(.layers, members.count + 3) else { return nil }
        let content = LayerTree.Layer()
        if space != .identity {
            content.transform = [.matrix(space)]
        }
        for member in members {
            guard SVGResourceBudget.spend() else { return nil }
            content.appendContents(.layer(makeClipMaskLayer(for: member)))
        }

        let region = LayerTree.Layer()
        if let nested, let clip = makeClip(id: nested, bounds: bounds) {
            apply(clip, to: region)
        }
        region.appendContents(.layer(content))

        let mask = LayerTree.Layer()
        mask.appendContents(.layer(region))
        return .mask(mask)
    }

    // SwiftDraw fork change. CSS Masking §6.1 unions each child's silhouette. Even-odd
    // paths and opposite nonzero windings can both cancel when concatenated. Keep a single
    // vector clip where the bounds prove separation, with linear work for large lists.
    private func canCombineClipShapes(_ shapes: [LayerTree.ClipShape]) -> Bool {
        guard shapes.count > 1 else { return true }
        var occupied: LayerTree.Rect?
        for shape in shapes {
            guard let bounds = shape.shape.bounds?.applying(shape.transform) else { return false }
            if let previous = occupied {
                guard
                    bounds.minX >= previous.maxX || previous.minX >= bounds.maxX
                        || bounds.minY >= previous.maxY || previous.minY >= bounds.maxY
                else { return false }
                occupied = previous.union(bounds)
            } else {
                occupied = bounds
            }
        }
        return true
    }

    /// The shapes and text a `<clipPath>` child contributes: a `<use>` contributes the shape or text
    /// it references directly; any other element is ignored (SVG 1.1 §14.3.5).
    func makeClipMembers(
        for element: DOM.GraphicsElement,
        inheriting rule: LayerTree.FillRule,
        visibility inherited: DOM.Visibility = .visible
    ) -> [ClipMember] {
        let attributes = DOM.presentationAttributes(for: element, styles: svg.styles)
        let visibility = attributes.visibility ?? inherited
        guard attributes.display != DOM.DisplayMode.none else { return [] }
        if visibility != .visible {
            guard let text = element as? DOM.Text, hasVisibleText(in: text, isClip: true) else { return [] }
        }
        let transform = createTransforms(from: attributes).toMatrix()
        let rule = attributes.clipRule ?? rule

        if let use = element as? DOM.Use {
            guard let id = use.href.fragmentID,
                let referenced = svg.firstGraphicsElement(with: id),
                !(referenced is DOM.Use)
            else { return [] }
            let translate = LayerTree.Transform.translate(tx: use.x ?? 0, ty: use.y ?? 0).toMatrix()
            // the cycle guard and reference budget that every <use> expansion spends
            return building(ObjectIdentifier(use), cycle: []) {
                makeClipMembers(for: referenced, inheriting: rule, visibility: visibility).map {
                    var member = $0
                    member.transform = member.transform.concatenated(translate).concatenated(transform)
                    return member
                }
            }
        }

        let shape = Self.makeShape(from: element)
        guard shape != nil || element is DOM.Text else { return [] }
        // CoreGraphics ignores a clip containing no path data. Discard empty members so
        // an entirely empty definition uses the explicit zero-sized clip.
        if case let .path(path) = shape, !path.segments.contains(where: { !$0.isMove && !$0.isClose }) {
            return []
        }
        return [
            ClipMember(
                element: element,
                shape: shape,
                transform: transform,
                rule: rule,
                visibility: visibility,
                clipID: attributes.clipPath?.fragmentID
            )
        ]
    }

    func makeClipMaskLayer(for member: ClipMember) -> LayerTree.Layer {
        let l = LayerTree.Layer()
        if member.transform != .identity {
            l.transform = [.matrix(member.transform)]
        }
        if let shape = member.shape {
            var state = State()
            state.fill = .color(.keyword(.white))
            state.fillRule = member.rule
            l.appendContents(makeShapeContents(from: shape, with: state))
            applyMemberClip(of: member, to: l)
        } else if let text = member.element as? DOM.Text {
            var state = createState(for: text, inheriting: State())
            state.visibility = member.visibility
            // a clip is the fill geometry only, so the text stays text rather than painted outlines
            state.fill = .color(.keyword(.white))
            state.fillOpacity = 1
            state.stroke = .color(.none)
            if let contents = makeTextContents(from: text, with: state, isClip: true) {
                l.appendContents(contents)
            }
            applyMemberClip(of: member, to: l, state: state)
        }
        return l
    }

    /// A `clip-path` on a `<clipPath>` child clips that child only, in the child's user space.
    private func applyMemberClip(of member: ClipMember, to layer: LayerTree.Layer, state: State? = nil) {
        guard let id = member.clipID,
            let clip = makeClip(id: id, bounds: { makeBoundingBox(for: member.element, state: state) })
        else { return }
        apply(clip, to: layer)
    }

    func apply(_ clip: Clip, to layer: LayerTree.Layer) {
        switch clip {
        case let .shapes(shapes, rule):
            layer.clip = shapes
            layer.clipRule = rule
        case let .mask(mask):
            guard let existing = layer.mask else {
                layer.mask = mask
                layer.maskIsClip = true
                return
            }
            // a mask and a clip together: the clip masks the mask's own contents
            let inner = LayerTree.Layer()
            inner.mask = mask
            existing.contents.forEach(inner.appendContents)
            let combined = LayerTree.Layer()
            // Only the clip uses a white silhouette. Keep the authored mask's color conversion.
            combined.maskType = existing.maskType
            combined.appendContents(.layer(inner))
            layer.mask = combined
        }
    }

    /// The region outside which a `<mask>` is zero (SVG 1.1 §14.4): nil when it cannot be resolved
    /// (an objectBoundingBox region on an element whose bounding box is unknown).
    func makeMaskRegion(for mask: DOM.Mask, bounds: LayerTree.Rect?) -> LayerTree.Rect? {
        let x = mask.x ?? .percentage(-10)
        let y = mask.y ?? .percentage(-10)
        let width = mask.width ?? .percentage(120)
        let height = mask.height ?? .percentage(120)

        switch mask.maskUnits ?? .objectBoundingBox {
        case .objectBoundingBox:
            guard let bounds else { return nil }
            func fraction(_ length: DOM.DashLength) -> LayerTree.Float {
                switch length {
                case .absolute(let value): return value
                case .percentage(let value): return value / 100
                case .em(let value): return value * DOM.FontSize.initial
                }
            }
            return LayerTree.Rect(
                x: bounds.x + fraction(x) * bounds.width,
                y: bounds.y + fraction(y) * bounds.height,
                width: fraction(width) * bounds.width,
                height: fraction(height) * bounds.height
            )
        case .userSpaceOnUse:
            let viewport =
                svg.viewBox.map { LayerTree.Size($0.width, $0.height) }
                ?? LayerTree.Size(LayerTree.Float(svg.width), LayerTree.Float(svg.height))
            func length(_ length: DOM.DashLength, _ reference: LayerTree.Float) -> LayerTree.Float {
                switch length {
                case .absolute(let value): return value
                case .percentage(let value): return value / 100 * reference
                case .em(let value): return value * DOM.FontSize.initial
                }
            }
            return LayerTree.Rect(
                x: length(x, viewport.width),
                y: length(y, viewport.height),
                width: length(width, viewport.width),
                height: length(height, viewport.height)
            )
        }
    }

    /// The object bounding box of an element in its own user space: the fill geometry of its shapes,
    /// without stroke (SVG 1.1 §7.11). A clip or a mask needs every child's geometry.
    /// A partial box could cut the unmeasured part away.
    /// - Parameter state: the element's computed state, when the caller has it. Text is measured with
    ///   its cascaded font, so without a state its bounding box is unknown.
    func makeBoundingBox(for element: DOM.GraphicsElement, state: State? = nil) -> LayerTree.Rect? {
        var visited = Set<String>()
        switch makeBounds(for: element, state: state, depth: 0, visited: &visited) {
        case .known(let rect): return rect
        case .empty, .unknown: return nil
        }
    }

    // SwiftDraw fork change. SVG 2 §8.10. Context paint is evaluated in the
    // caller's user space. Measure every shape there before combining siblings.
    // The outer use's translation already belongs to that space (SVG 2 §5.5.2).
    func makeContextBounds(for use: DOM.Use, state: State) -> LayerTree.Rect? {
        var visited = Set<String>()
        let bounds = makeBounds(for: use, state: state, depth: 0, visited: &visited, purpose: .contextPaint)
        if case .unknown = bounds { measurement.reportPartialPaintBounds() }
        guard case .known(let box) = bounds else { return nil }
        return box
    }

    enum Bounds {
        case known(LayerTree.Rect)
        /// no geometry (an empty group, a move-only path): ignored by the enclosing container
        case empty
        /// geometry this platform-independent builder cannot measure (text)
        case unknown
    }

    private enum BoundsPurpose { case clipOrMask, contextPaint }

    /// Measurement keeps its own visited set, depth cap and step budget. Both uses must place
    /// geometry in the caller's space before combining siblings. Turning a rectangle around
    /// an entire label would count the empty corners between the path and its bounding box.
    private func makeBounds(
        for element: DOM.GraphicsElement,
        state: State?,
        depth: Int,
        visited: inout Set<String>,
        purpose: BoundsPurpose = .clipOrMask,
        projection: LayerTree.Transform.Matrix = .identity
    ) -> Bounds {
        guard depth < 32, measurement.spend() else { return .unknown }

        if purpose == .clipOrMask, let path = element as? DOM.Path {
            // Measure the local region during expansion, within the existing per-command
            // charge. A separate projection for an instance paint still spends geometryWork.
            var finder = LayerTree.Path.BoundsFinder()
            do {
                try Self.visitPathSegments(from: path) { segment in
                    finder.updateBounds(for: segment.applying(matrix: projection))
                }
            } catch {
                return .unknown
            }
            return finder.measuredBounds
        } else if let shape = Self.makeShape(from: element) {
            return shape.projectedBounds(in: projection)
        } else if let object = element as? DOM.ForeignObject {
            if object.width <= 0 || object.height <= 0 { return .empty }
            let rect = LayerTree.Rect(x: object.x, y: object.y, width: object.width, height: object.height)
            return Bounds(rect.applying(projection))
        } else if let image = element as? DOM.Image {
            // A disabled image cannot acquire a positive area by rotating its viewport.
            if let width = image.width, width <= 0 { return .empty }
            if let height = image.height, height <= 0 { return .empty }
            if purpose == .contextPaint, image.width == nil || image.height == nil {
                guard let size = intrinsicSize(for: image), size.width > 0, size.height > 0 else { return .unknown }
                let frame = LayerTree.Image.frame(
                    origin: .init(image.x ?? 0, image.y ?? 0),
                    width: image.width,
                    height: image.height,
                    intrinsic: size
                )
                return Bounds(frame.applying(projection))
            }
            guard let width = image.width, let height = image.height else { return .unknown }
            let rect = LayerTree.Rect(x: image.x ?? 0, y: image.y ?? 0, width: width, height: height)
            return Bounds(rect.applying(projection))
        } else if let use = element as? DOM.Use {
            guard let id = use.href.fragmentID,
                let referenced = svg.firstGraphicsElement(with: id)
            else { return .empty }
            guard visited.insert(id).inserted else { return .empty }
            defer { visited.remove(id) }
            let referencedState = state.map { createState(for: referenced, inheriting: $0) }
            guard referenced.passesConditions(languages: languages),
                referencedState?.display != DOM.DisplayMode.none
            else { return .empty }
            guard
                let transform = boundsTransform(
                    for: referenced,
                    use: use,
                    omitUsePosition: purpose == .contextPaint && depth == 0
                )
            else { return .empty }
            return makeBounds(
                for: referenced,
                state: referencedState,
                depth: depth + 1,
                visited: &visited,
                purpose: purpose,
                projection: transform.concatenated(projection)
            )
        } else if let container = element as? any ContainerElement {
            var result: LayerTree.Rect?
            var selected = false
            for child in container.childElements {
                if selected { break }
                guard SVGResourceBudget.spend() else { return .unknown }
                guard child.passesConditions(languages: languages) else { continue }
                selected = element is DOM.Switch
                guard !(child is DOM.Symbol) else { continue }
                let childAttributes = DOM.presentationAttributes(for: child, styles: svg.styles)
                guard childAttributes.display != DOM.DisplayMode.none else { continue }
                if selected, let object = child as? DOM.ForeignObject, object.width > 0, object.height > 0 {
                    // Follow makeSwitchContents for statically unsupported labels without
                    // constructing a second label layout during geometry measurement.
                    #if canImport(CoreText) && canImport(ImageIO)
                    selected = object.content != nil
                    #else
                    selected = false
                    #endif
                    if !selected { continue }
                }
                var mapping = createTransforms(from: childAttributes)
                if let nested = child as? DOM.SVG {
                    guard nested.hasViewport() else { continue }
                    mapping += Self.viewportTransform(of: nested, width: nested.width, height: nested.height)
                }
                let transform = mapping.toMatrix()
                let childState = state.map { createState(for: child, inheriting: $0) }
                switch makeBounds(
                    for: child,
                    state: childState,
                    depth: depth + 1,
                    visited: &visited,
                    purpose: purpose,
                    projection: transform.concatenated(projection)
                ) {
                case .unknown:
                    // Keep known siblings for a paint. A clip or a mask needs
                    // the whole box to avoid cropping unmeasured content.
                    guard purpose == .contextPaint, SVGResourceBudget.spend(0) else { return .unknown }
                    measurement.reportPartialPaintBounds()
                    continue
                case .empty:
                    continue
                case .known(let childBounds):
                    let union = result.map { $0.union(childBounds) } ?? childBounds
                    // a union reaching infinity (1e308 + 1e308) carries no usable geometry
                    guard case .known(let checked) = Bounds(union) else { continue }
                    result = checked
                }
            }
            return result.map(Bounds.known) ?? .empty
        } else if let text = element as? DOM.Text {
            guard let state, let bounds = makeTextBounds(for: text, with: state, projection: projection)
            else { return .unknown }
            return Bounds(bounds)
        }
        return .empty
    }

    private func boundsTransform(
        for referenced: DOM.GraphicsElement,
        use: DOM.Use,
        omitUsePosition: Bool
    ) -> LayerTree.Transform.Matrix? {
        if let symbol = referenced as? DOM.Symbol {
            let viewport = makeSymbolViewport(for: use, symbol: symbol)
            guard viewport.width > 0, viewport.height > 0, viewport.width.isFinite, viewport.height.isFinite else {
                return nil
            }
            // Measure the geometry, without clipping it to the viewport.
            return Self.makeSymbolTransform(
                symbol,
                x: omitUsePosition ? (symbol.x ?? 0) : viewport.x,
                y: omitUsePosition ? (symbol.y ?? 0) : viewport.y,
                width: viewport.width,
                height: viewport.height
            ).toMatrix()
        }
        var mapping = createTransforms(from: DOM.presentationAttributes(for: referenced, styles: svg.styles))
        if let nested = referenced as? DOM.SVG {
            guard nested.hasViewport(for: use) else { return nil }
            mapping += Self.viewportTransform(
                of: nested,
                width: use.width ?? nested.width,
                height: use.height ?? nested.height
            )
        }
        let transform = mapping.toMatrix()
        if omitUsePosition { return transform }
        return transform.concatenated(LayerTree.Transform.translate(tx: use.x ?? 0, ty: use.y ?? 0).toMatrix())
    }
}

private extension LayerTree.Path.BoundsFinder {
    var measuredBounds: LayerTree.Builder.Bounds {
        .init(LayerTree.Rect(x: min.x, y: min.y, width: max.x - min.x, height: max.y - min.y))
    }
}

private extension LayerTree.Shape {
    func projectedBounds(in transform: LayerTree.Transform.Matrix) -> LayerTree.Builder.Bounds {
        guard SVGResourceBudget.spend(geometryWork) else { return .unknown }
        switch self {
        case .line(let points), .polygon(let points):
            guard points.count > 1 else { return .empty }
            var low = LayerTree.Point.maximum
            var high = LayerTree.Point.minimum
            for (index, point) in points.enumerated() {
                if index.isMultiple(of: 256), !SVGResourceBudget.spend(0) { return .unknown }
                let placed = transform.transform(point: point)
                low = low.minimum(combining: placed)
                high = high.maximum(combining: placed)
            }
            return .init(LayerTree.Rect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y))
        case .path(let path):
            // Find extrema of the transformed curves without copying the entire segment array.
            var finder = LayerTree.Path.BoundsFinder()
            for (index, segment) in path.segments.enumerated() {
                if index.isMultiple(of: 256), !SVGResourceBudget.spend(0) { return .unknown }
                finder.updateBounds(for: segment.applying(matrix: transform))
            }
            return finder.measuredBounds
        case .rect(let rect, let radii):
            guard radii.width > 0, radii.height > 0 else { return .init(rect.applying(transform)) }
            return .init(rect.projected(with: radii, by: transform))
        case .ellipse(let rect):
            return .init(rect.projected(with: .init(rect.width / 2, rect.height / 2), by: transform))
        }
    }
}

private extension LayerTree.Rect {
    /// A rounded rectangle is the sum of an inset rectangle and its elliptical corner.
    /// Project the two half extents separately. For an ellipse the inset rectangle is a point.
    func projected(with radii: LayerTree.Size, by matrix: LayerTree.Transform.Matrix) -> Self {
        func extent(_ a: LayerTree.Float, _ b: LayerTree.Float) -> LayerTree.Float {
            let x = abs(Double(a)), y = abs(Double(b))
            let rx = Double(radii.width), ry = Double(radii.height)
            let corner = ((x * rx) * (x * rx) + (y * ry) * (y * ry)).squareRoot()
            let inset = x * (Double(width) / 2 - rx) + y * (Double(height) / 2 - ry)
            return LayerTree.Float(inset + corner)
        }
        let center = matrix.transform(point: self.center)
        let dx = extent(matrix.a, matrix.c)
        let dy = extent(matrix.b, matrix.d)
        return Self(x: center.x - dx, y: center.y - dy, width: 2 * dx, height: 2 * dy)
    }
}

extension LayerTree.Builder.Bounds {
    /// Non-finite or negative-sized bounds (a move-only path, NaN from 0 × inf) carry no geometry.
    init(_ rect: LayerTree.Rect) {
        let values = [rect.x, rect.y, rect.width, rect.height]
        guard values.allSatisfy(\.isFinite), rect.width >= 0, rect.height >= 0 else {
            self = .empty
            return
        }
        self = .known(rect)
    }
}

/// Ids of the clip paths being resolved, to drop cycles.
final class ActiveClipSet {
    private var ids = Set<String>()

    var count: Int { ids.count }

    func insert(_ id: String) -> (inserted: Bool, memberAfterInsert: String) {
        ids.insert(id)
    }

    func remove(_ id: String) {
        ids.remove(id)
    }
}

extension LayerTree.Builder {

    /// Bounds the elements visited measuring bounding boxes, document-wide: `visited` only cuts cycles,
    /// and non-cyclic `<use>` fan-out (4 uses per level) is exponential. Past the budget every box is
    /// unknown, so bbox clips and mask regions degrade to none rather than hide content.
    final class MeasurementBudget {
        static let maxSteps = 250_000
        private(set) var steps = 0
        private var reportedPartialPaintBounds = false

        func reportPartialPaintBounds() {
            guard !reportedPartialPaintBounds, SVGResourceBudget.spend(0) else { return }
            reportedPartialPaintBounds = true
            LogSink.warning("Approximating context paint with the available geometry.")
        }

        func spend() -> Bool {
            guard steps < Self.maxSteps, SVGResourceBudget.spend() else { return false }
            steps += 1
            return true
        }
    }
}

extension LayerTree.ClipShape {
    /// A clip that nothing passes through.
    static var empty: Self {
        LayerTree.ClipShape(shape: .rect(within: .zero, radii: .zero), transform: .identity)
    }
}

extension LayerTree.Rect {

    func applying(_ matrix: LayerTree.Transform.Matrix) -> LayerTree.Rect {
        guard matrix != .identity else { return self }
        let points = [
            LayerTree.Point(x, y),
            LayerTree.Point(x + width, y),
            LayerTree.Point(x, y + height),
            LayerTree.Point(x + width, y + height),
        ].map(matrix.transform(point:))
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        let minX = xs.min()!, minY = ys.min()!
        return LayerTree.Rect(x: minX, y: minY, width: xs.max()! - minX, height: ys.max()! - minY)
    }

    func union(_ other: LayerTree.Rect) -> LayerTree.Rect {
        let minX = Swift.min(x, other.x)
        let minY = Swift.min(y, other.y)
        let maxX = Swift.max(x + width, other.x + other.width)
        let maxY = Swift.max(y + height, other.y + other.height)
        return LayerTree.Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
