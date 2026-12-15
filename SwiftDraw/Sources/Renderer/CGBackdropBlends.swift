// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM

enum CGBackdropBlends {
    /// Quartz clamps color dodge and burn after multiplying by coverage. The SVG and PDF formulas
    /// clamp the *straight* blended color first. Even 25% yellow over green can otherwise turn
    /// the whole background bright green. Additive blending has no equivalent PDF operator.
    ///
    /// Lower these three operations to the existing bounded sRGB filter evaluator. Only paints
    /// up to the affected sibling in the same isolation group participate. Subsequent paint
    /// (in particular labels on top of the artwork) stays vector.
    static func prepare(in root: LayerTree.Layer, size: LayerTree.Size) {
        let provider = CGProvider()
        let page = CGRect(x: 0, y: 0, width: CGFloat(size.width), height: CGFloat(size.height))
        var pending: [Step] = [.begin(root, page)]
        var output: [Paint] = []
        var sourceDepth = 0
        // A marker shares the same layers across its vertices. Keep the tree
        // unchanged while collecting placements, so visiting one vertex cannot
        // consume a blend mode or clip the filter to that vertex's viewport.
        var sources = [ObjectIdentifier: LayerTree.Layer]()
        var groupIndices = [ObjectIdentifier: Int]()
        var groups = [Group]()
        while let step = pending.popLast() {
            guard SVGResourceBudget.spend() else { return }
            switch step {
            case .paint(let item):
                output.append(Paint(item))
            case .begin(let layer, let parent):
                // The generated filter-image commands recurse for nested foregrounds.
                if layer.backdropMode != nil {
                    sourceDepth += 1
                    guard SVGResourceBudget.allows(.recursiveDepth, sourceDepth) else { return }
                }
                let transform = provider.createTransform(from: layer.transform.toMatrix())
                let viewport = parent.applying(transform.inverted())
                pending.append(.end(layer, output.count, viewport))
                for child in layer.contents.reversed() {
                    if case .layer(let next) = child {
                        pending.append(.begin(next, viewport))
                    } else {
                        pending.append(.paint(child))
                    }
                }
            case .end(let layer, let start, let viewport):
                guard SVGResourceBudget.spend(output.count - start) else { return }
                let mode = layer.backdropMode
                if mode != nil { sourceDepth -= 1 }
                let changed = output[start...].contains { $0.mode != nil }
                if changed, layer !== root, layer.passesBackdrop {
                    // A plain <g transform> does not isolate its children. Carry the transform
                    // with both parts of the group until an actual compositing boundary.
                    guard !layer.transform.isEmpty || !layer.clip.isEmpty || layer.paintSpace != nil else { continue }
                    guard SVGResourceBudget.consume(.layers, output.count - start) else { return }
                    for index in start..<output.endIndex {
                        let wrapper = LayerTree.Layer()
                        wrapper.transform = layer.transform
                        wrapper.paintSpace = layer.paintSpace
                        wrapper.clip = layer.clip
                        wrapper.clipRule = layer.clipRule
                        wrapper.clipUnits = layer.clipUnits
                        wrapper.contents = [output[index].item]
                        output[index].item = .layer(wrapper)
                    }
                    continue
                }
                if changed {
                    let key = ObjectIdentifier(layer)
                    if let index = groupIndices[key] {
                        groups[index].viewport = groups[index].viewport.union(viewport)
                    } else {
                        guard SVGResourceBudget.spend(output.count - start) else { return }
                        groupIndices[key] = groups.count
                        groups.append(Group(layer: layer, paints: Array(output[start...]), viewport: viewport))
                    }
                }
                if mode != nil { sources[ObjectIdentifier(layer)] = layer }
                output.removeSubrange(start...)
                output.append(Paint(.layer(layer), mode))
            }
        }

        guard SVGResourceBudget.spend(sources.count) else { return }
        for layer in sources.values {
            layer.blend = .normal
            layer.isolated = true
        }
        // Resolve each boundary once, children first. The renderer intersects this
        // local region with each placement's actual clip before allocating pixels.
        for group in groups {
            guard SVGResourceBudget.spend(group.paints.count) else { return }
            group.layer.contents = composite(group.paints, in: group.viewport)
        }
    }

    private struct Group {
        let layer: LayerTree.Layer
        let paints: [Paint]
        var viewport: CGRect
    }

    private enum Step {
        case begin(LayerTree.Layer, CGRect)
        case paint(LayerTree.Layer.Contents)
        case end(LayerTree.Layer, Int, CGRect)
    }

    private struct Paint {
        var item: LayerTree.Layer.Contents
        let mode: DOM.MixBlendMode?

        init(_ item: LayerTree.Layer.Contents, _ mode: DOM.MixBlendMode? = nil) {
            self.item = item
            self.mode = mode
        }
    }

    private static func composite(_ paints: [Paint], in viewport: CGRect) -> [LayerTree.Layer.Contents] {
        let region = LayerTree.Rect(
            x: LayerTree.Float(viewport.minX),
            y: LayerTree.Float(viewport.minY),
            width: LayerTree.Float(viewport.width),
            height: LayerTree.Float(viewport.height)
        )
        var backdrop: [LayerTree.Layer.Contents] = []
        var nesting = 0
        for paint in paints {
            guard let mode = paint.mode, case .layer(let source) = paint.item, !backdrop.isEmpty else {
                backdrop.append(paint.item)
                continue
            }
            nesting += 1
            guard SVGResourceBudget.allows(.recursiveDepth, nesting), SVGResourceBudget.consume(.layers, 1),
                SVGResourceBudget.consume(.commands, 3)
            else { return [] }
            // If the inverse viewport overflows, keep the ordinary CG operator. Never discard
            // other paint in this group because one transform cannot be rasterized.
            guard region.x.isFinite, region.y.isFinite, region.width.isFinite, region.height.isFinite,
                region.width > 0, region.height > 0
            else {
                source.blend = .mix(mode)
                backdrop.append(paint.item)
                continue
            }
            let operation: LayerTree.FilterLayer.Effect
            switch mode {
            case .blend(let mode): operation = .blend(mode)
            case .plusLighter: operation = .composite(.lighter)
            }
            let group = LayerTree.Layer()
            group.contents = backdrop
            let image = LayerTree.FilterLayer.Image(layer: source, isPixelated: false)
            group.backdropFilter = LayerTree.FilterLayer(
                region: region,
                primitives: [
                    .init(effect: .image(image), inputs: [], subregion: region, colorInterpolation: .sRGB),
                    .init(
                        effect: operation,
                        inputs: [.primitive(0), .sourceGraphic],
                        subregion: region,
                        colorInterpolation: .sRGB
                    ),
                ]
            )
            backdrop = [.layer(group)]
        }
        return backdrop
    }
}

private extension LayerTree.Layer {
    var passesBackdrop: Bool {
        opacity == 1 && !isolated && blend == .normal && filters.isEmpty && backdropFilter == nil && mask == nil
    }

    var backdropMode: DOM.MixBlendMode? {
        guard case .mix(let mode) = blend, mode.needsBackdrop else { return nil }
        return mode
    }
}
#endif
