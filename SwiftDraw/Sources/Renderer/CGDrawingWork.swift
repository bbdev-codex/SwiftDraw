// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM

/// Cumulative work for checked drawing. Reusing a path or an image saves storage,
/// but each placement still visits geometry and paints its own visible pixels.
struct CGDrawingWork {
    struct Stroke {
        var width: CGFloat = 1
        var cap: CGLineCap = .butt
        var join: CGLineJoin = .miter
        var miterLimit: CGFloat = 10

        var coverage: CGFloat {
            let capScale: CGFloat = cap == .square ? CGFloat(2).squareRoot() : 1
            let joinScale: CGFloat = join == .miter ? max(1, miterLimit) : 1
            return abs(width) / 2 * max(capScale, joinScale)
        }
    }

    var stroke = Stroke()
    /// The command buffer retains its immutable paths for the duration of the traversal.
    private var paths = [ObjectIdentifier: (elements: Int, bounds: CGRect)]()

    mutating func charge(_ command: RendererCommand<CGTypes>, in context: CGContext) -> Bool {
        switch command {
        case .setLine(let width): stroke.width = width
        case .setLineCap(let cap): stroke.cap = cap
        case .setLineJoin(let join): stroke.join = join
        case .setLineMiter(let limit): stroke.miterLimit = limit
        case .setLineDash(_, let lengths):
            return lengths.isEmpty || SVGExecution.spend(lengths.count)
        case .fill(let path, _):
            return charge(path, expansion: 0, pixelsPerUnit: 512, in: context)
        case .stroke(let path):
            return charge(path, expansion: stroke.coverage, pixelsPerUnit: 512, in: context)
        case .clipStrokeOutline(let path):
            return charge(path, expansion: stroke.coverage, pixelsPerUnit: 256, in: context)
        case .setClip(let path, _):
            return charge(path, expansion: 0, pixelsPerUnit: 256, in: context)
        case .draw(_, let rect):
            return chargePaint(rect, pixelsPerUnit: 64, in: context)
        case .drawLinearGradient(let gradient, _, _), .drawRadialGradient(let gradient, _, _, _, _):
            // Gradients extend before and after their stops, across the whole current clip.
            return SVGExecution.spend(gradient.stopCount) && chargePaint(nil, pixelsPerUnit: 64, in: context)
        default:
            break
        }
        return true
    }

    private mutating func charge(
        _ path: CGPath,
        expansion: CGFloat,
        pixelsPerUnit: Int,
        in context: CGContext
    ) -> Bool {
        let id = ObjectIdentifier(path)
        let geometry: (elements: Int, bounds: CGRect)
        if let cached = paths[id] {
            geometry = cached
        } else {
            var elements = 0
            path.applyWithBlock { _ in elements += 1 }
            geometry = (elements, path.boundingBox)
            paths[id] = geometry
        }
        guard SVGExecution.spend(geometry.elements) else { return false }
        guard !geometry.bounds.isNull else { return true }
        let bounds = geometry.bounds.insetBy(dx: -expansion, dy: -expansion)
        return chargePaint(bounds, pixelsPerUnit: pixelsPerUnit, in: context)
    }

    private func chargePaint(_ bounds: CGRect?, pixelsPerUnit: Int, in context: CGContext) -> Bool {
        let pixels = context.visiblePaintPixels(in: bounds)
        guard pixels >= 0 else { return SVGExecution.spend(-1) }
        return pixels < pixelsPerUnit || SVGExecution.spend(pixels / pixelsPerUnit)
    }
}

extension CGContext {
    /// Intersect the mapped paint bounds with the device-space clip. Transforming
    /// an enclosing box twice can inflate a sheared clip far beyond the destination.
    func visiblePaintPixels(in bounds: CGRect? = nil) -> Int {
        let transform = userSpaceToDeviceSpaceTransform
        let visible: CGRect
        if transform.b == 0, transform.c == 0 {
            let clip = boundingBoxOfClipPath
            let userBounds = bounds?.intersection(clip) ?? clip
            guard !userBounds.isEmpty else { return 0 }
            visible = userBounds.applying(transform)
        } else {
            let determinant = transform.a * transform.d - transform.b * transform.c
            guard determinant.isFinite else { return -1 }
            guard determinant != 0 else { return 0 }
            saveGState()
            concatenate(transform.inverted())
            let clip = boundingBoxOfClipPath
            restoreGState()
            visible = bounds.map { clip.intersection($0.applying(transform)) } ?? clip
        }
        guard !visible.isEmpty else { return 0 }
        return SVGExecution.pixelCount(visible.integral.size)
    }
}
#endif
