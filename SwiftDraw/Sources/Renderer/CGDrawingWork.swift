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
        var dashesPerUnit: CGFloat = 0

        var coverage: CGFloat {
            let capScale: CGFloat = cap == .square ? CGFloat(2).squareRoot() : 1
            let joinScale: CGFloat = join == .miter ? max(1, miterLimit) : 1
            return abs(width) / 2 * max(capScale, joinScale)
        }
    }

    /// What a saved graphics state restores.
    struct Paint {
        var stroke = Stroke()
        var pattern: CGTransformingPattern?
        private var fillAlpha: CGFloat = 1
        private var strokeAlpha: CGFloat = 1
        private var alpha: CGFloat = 1

        mutating func apply(_ command: RendererCommand<CGTypes>) {
            switch command {
            case .setLine(let width): stroke.width = width
            case .setLineCap(let cap): stroke.cap = cap
            case .setLineJoin(let join): stroke.join = join
            case .setLineMiter(let limit): stroke.miterLimit = limit
            case .setLineDash(_, let lengths):
                let period = lengths.reduce(0, +)
                stroke.dashesPerUnit = period > 0 ? CGFloat(lengths.count) / 2 / period : 0
            case .setFill(let color):
                pattern = nil
                fillAlpha = color.alpha
            case .setFillPattern(let pattern):
                self.pattern = pattern
                fillAlpha = 1
            case .setStroke(let color): strokeAlpha = color.alpha
            case .setAlpha(let alpha): self.alpha = alpha
            // the layer is composited with it
            case .pushTransparencyLayer: alpha = 1
            default: break
            }
        }

        /// Mixing a pixel with the one below takes several times as long as replacing it.
        func pixelsPerUnit(_ coverage: Coverage) -> Int {
            switch coverage {
            case .fill: alpha * fillAlpha < 1 ? 128 : 512
            case .stroke: alpha * strokeAlpha < 1 ? 128 : 512
            case .clip, .strokeOutline: 256
            }
        }
    }

    var paint = Paint()
    /// The fill that shows a tile has paid for everything in it.
    let isTile: Bool

    init(isTile: Bool = false) {
        self.isTile = isTile
    }

    private struct Geometry {
        var elements = 0
        var bounds = CGRect.null
        /// One subpath made of lines alone.
        var isPolyline = true
        /// The length of a polyline.
        var length: CGFloat = 0

        /// A short path is bounded by the charge for its elements, unless it is cut into dashes.
        func hasCostlyEdges(_ stroke: Stroke?) -> Bool {
            elements > 12 || (stroke?.dashesPerUnit ?? 0) > 0
        }
    }

    /// The command buffer retains its immutable paths for the duration of the traversal.
    private var paths = [ObjectIdentifier: Geometry]()
    private var tiles = [TileKey: CGFloat]()
    private var groups = [Int: Group]()
    private var raster = CGRasterWork()

    mutating func charge(_ command: RendererCommand<CGTypes>, in context: CGContext) -> Bool {
        paint.apply(command)
        switch command {
        case .setLineDash(_, let lengths):
            return lengths.isEmpty || SVGExecution.spend(lengths.count)
        case .fill(let path, _):
            return charge(path, as: .fill, in: context) && chargeTiles(in: path, of: context)
        case .stroke(let path):
            return charge(path, as: .stroke, in: context)
        case .clipStrokeOutline(let path):
            return charge(path, as: .strokeOutline, in: context)
        case .setClip(let path, _):
            return charge(path, as: .clip, in: context)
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

    enum Coverage {
        case fill, clip, stroke, strokeOutline

        var isOutline: Bool { self == .stroke || self == .strokeOutline }
    }

    private mutating func charge(_ path: CGPath, as coverage: Coverage, in context: CGContext) -> Bool {
        let geometry = geometry(of: path)
        guard SVGExecution.spend(geometry.elements) else { return false }
        guard !geometry.bounds.isNull else { return true }
        let expansion = coverage.isOutline ? paint.stroke.coverage : 0
        let bounds = geometry.bounds.insetBy(dx: -expansion, dy: -expansion)
        if geometry.hasCostlyEdges(coverage.isOutline ? paint.stroke : nil) {
            let transform = context.userSpaceToDeviceSpaceTransform
            let units = edgeUnits(
                of: path,
                geometry,
                bounds: bounds.applying(transform),
                as: coverage,
                stroke: paint.stroke,
                transform: transform,
                clip: context.boundingBoxOfClipPath.applying(transform)
            )
            guard units < 1 || SVGExecution.spend(Int(exactly: units.rounded()) ?? -1) else { return false }
        }
        return chargePaint(bounds, pixelsPerUnit: paint.pixelsPerUnit(coverage), in: context)
    }

    private mutating func geometry(of path: CGPath) -> Geometry {
        let id = ObjectIdentifier(path)
        if let cached = paths[id] { return cached }
        var geometry = Geometry(bounds: path.boundingBox)
        var current = CGPoint.zero
        path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint:
                geometry.isPolyline = geometry.isPolyline && geometry.elements == 0
                current = element.pointee.points[0]
            case .addLineToPoint:
                let end = element.pointee.points[0]
                geometry.length += current.distance(to: end)
                current = end
            case .addQuadCurveToPoint, .addCurveToPoint:
                geometry.isPolyline = false
            default:
                break
            }
            geometry.elements += 1
        }
        paths[id] = geometry
        return geometry
    }

    /// Overlapping edges cost far more than the path elements and the pixels they cover.
    /// The bounds and the clip are those in device space.
    private mutating func edgeUnits(
        of path: CGPath,
        _ geometry: Geometry,
        bounds: CGRect,
        as coverage: Coverage,
        stroke: Stroke,
        transform: CGAffineTransform,
        clip: CGRect
    ) -> CGFloat {
        let scale = abs(transform.a * transform.d - transform.b * transform.c).squareRoot()
        guard scale > 0, scale.isFinite else { return 0 }
        let outline = CGRasterWork.Outline(
            width: abs(stroke.width) * scale,
            hasRoundCaps: stroke.cap == .round,
            dashesPerUnit: stroke.dashesPerUnit / scale
        )
        let lines = CGFloat(geometry.elements) + geometry.length * stroke.dashesPerUnit
        let visits: CGFloat
        if coverage == .stroke, geometry.isPolyline, lines > CGRasterWork.maxWholeLines {
            visits = CGRasterWork.linesEstimate(
                path,
                bounds: bounds,
                clip: clip,
                transform: transform,
                outline: outline
            )
        } else {
            visits = raster.estimate(
                path,
                elements: geometry.elements,
                bounds: bounds,
                clip: clip,
                transform: transform,
                outline: coverage.isOutline ? outline : nil
            )
        }
        return visits / CGRasterWork.visitsPerUnit
    }

    private func chargePaint(_ bounds: CGRect?, pixelsPerUnit: Int, in context: CGContext) -> Bool {
        let pixels = context.visiblePaintPixels(in: bounds)
        guard pixels >= 0 else { return SVGExecution.spend(-1) }
        return pixels < pixelsPerUnit || SVGExecution.spend(pixels / pixelsPerUnit)
    }
}

// MARK: - Reading ahead

extension CGDrawingWork {

    /// The graphics state at a command that is not drawn yet.
    private struct State {
        var paint = Paint()
        /// user space to device space
        var transform: CGAffineTransform
        /// in device space
        var clip: CGRect

        mutating func apply(_ command: RendererCommand<CGTypes>, saved: inout [State]) {
            paint.apply(command)
            switch command {
            case .pushState: saved.append(self)
            case .popState: self = saved.popLast() ?? self
            case .concatenate(let other): transform = other.concatenating(transform)
            case .translate(let x, let y): transform = transform.translatedBy(x: x, y: y)
            case .rotate(let angle): transform = transform.rotated(by: angle)
            case .scale(let x, let y): transform = transform.scaledBy(x: x, y: y)
            default: break
            }
        }

        /// The part of device space that shows `bounds`, or all of it when that is not known.
        func visible(_ bounds: CGRect?) -> CGRect {
            guard let mapped = bounds?.applying(transform), !mapped.isNull else { return bounds == nil ? clip : .null }
            guard mapped.minX.isFinite, mapped.minY.isFinite, mapped.maxX.isFinite, mapped.maxY.isFinite
            else { return clip }
            return mapped.intersection(clip)
        }

        func pixels(in bounds: CGRect? = nil) -> CGFloat {
            let visible = visible(bounds)
            return visible.isEmpty ? 0 : visible.width * visible.height
        }
    }

    /// What a transparency layer paints.
    struct Group {
        private(set) var pixels = 0
        /// In the user space of the layer, with room for antialiasing. Nil when nothing can show.
        private(set) var area: CGRect?

        /// - Parameters:
        ///   - painted: a part of device space. Inside a layer Core Graphics reports another one, so this is
        ///     not mapped through the transform of the context.
        fileprivate init(painted: CGRect, transform: CGAffineTransform) {
            let determinant = transform.a * transform.d - transform.b * transform.c
            guard !painted.isNull, determinant.isFinite, determinant != 0 else { return }
            pixels = SVGExecution.pixelCount(painted.integral.size)
            area = painted.insetBy(dx: -2, dy: -2).applying(transform.inverted())
        }
    }

    /// Measures the layer opened at `index`, and those inside it in the same pass, so each command is visited once.
    mutating func group(
        at index: Int,
        of commands: [RendererCommand<CGTypes>],
        in context: CGContext
    ) -> Group {
        if let known = groups[index] { return known }
        var state = State(
            paint: paint,
            transform: context.userSpaceToDeviceSpaceTransform,
            clip: context.deviceClipBounds
        )
        var saved = [State]()
        var open = [(index: Int, transform: CGAffineTransform, painted: CGRect)]()
        for position in index..<commands.count {
            let command = commands[position]
            state.apply(command, saved: &saved)
            let painted: CGRect
            switch command {
            case .pushTransparencyLayer, .beginSingleFill:
                open.append((position, state.transform, .null))
                continue
            case .popTransparencyLayer, .endSingleFill:
                let closed = open.removeLast()
                let group = Group(painted: closed.painted, transform: closed.transform)
                groups[closed.index] = group
                guard !open.isEmpty else {
                    _ = SVGExecution.spend((position - index) / 16)
                    return group
                }
                painted = closed.painted
            case .setClip(let path, _):
                state.clip = state.visible(geometry(of: path).bounds)
                continue
            case .fill(let path, _):
                painted = state.visible(geometry(of: path).bounds)
            case .stroke(let path):
                let reach = state.paint.stroke.coverage
                painted = state.visible(geometry(of: path).bounds.insetBy(dx: -reach, dy: -reach))
            case .draw(_, let rect):
                painted = state.visible(rect)
            case .drawLinearGradient, .drawRadialGradient, .pushFilterLayer:
                painted = state.clip
            default:
                continue
            }
            open[open.count - 1].painted = open[open.count - 1].painted.union(painted)
        }
        return Group(painted: context.deviceClipBounds, transform: context.userSpaceToDeviceSpaceTransform)
    }
}

// MARK: - Tiles

extension CGDrawingWork {

    private struct TileKey: Hashable {
        let contents: UnsafeRawPointer?
        let scale: [CGFloat]
    }

    /// Core Graphics records a tile once, for a bitmap as well as a page, and then repeats its contents for each
    /// one that shows. With patterns inside patterns, a few hundred bytes can keep the reader of a small PDF
    /// busy for minutes. So the fill pays for all of them, before any is drawn.
    private mutating func chargeTiles(in path: CGPath, of context: CGContext) -> Bool {
        guard !isTile, let pattern = paint.pattern else { return true }
        let units = tileUnits(
            of: pattern,
            in: geometry(of: path).bounds.intersection(context.boundingBoxOfClipPath),
            transform: context.userSpaceToDeviceSpaceTransform
        )
        return SVGExecution.spend(Int(exactly: units.rounded(.up)) ?? -1)
    }

    /// - Parameters:
    ///   - visible: the part that the fill shows, in user space
    ///   - transform: user space to device space
    private mutating func tileUnits(
        of pattern: CGTransformingPattern,
        in visible: CGRect,
        transform: CGAffineTransform
    ) -> CGFloat {
        let count = pattern.repeatCount(in: visible)
        guard count > 0 else { return count == 0 ? 0 : .infinity }
        return CGFloat(count) * unitsOfOneTile(pattern, transform: pattern.transform.concatenating(transform))
    }

    /// A command takes about a microsecond each time, as one unit does.
    private mutating func unitsOfOneTile(_ pattern: CGTransformingPattern, transform: CGAffineTransform) -> CGFloat {
        let contents = pattern.contents
        let key = TileKey(
            contents: contents.withUnsafeBytes { $0.baseAddress },
            scale: [transform.a, transform.b, transform.c, transform.d]
        )
        if let known = tiles[key] { return known }
        guard SVGExecution.spend(contents.count) else { return .infinity }

        var state = State(transform: transform, clip: pattern.bounds.applying(transform))
        var saved = [State]()
        var total: CGFloat = 1
        for command in contents {
            total += 1
            state.apply(command, saved: &saved)
            switch command {
            case .setClip(let path, _):
                total += units(of: path, as: .clip, in: state)
                state.clip = state.visible(geometry(of: path).bounds)
            case .fill(let path, _):
                total += units(of: path, as: .fill, in: state)
                let determinant = state.transform.a * state.transform.d - state.transform.b * state.transform.c
                guard let inner = state.paint.pattern, determinant != 0, determinant.isFinite else { continue }
                let clip = state.clip.applying(state.transform.inverted())
                let visible = geometry(of: path).bounds.intersection(clip)
                total += tileUnits(of: inner, in: visible, transform: state.transform)
            case .stroke(let path):
                total += units(of: path, as: .stroke, in: state)
            case .clipStrokeOutline(let path):
                total += units(of: path, as: .strokeOutline, in: state)
            case .draw(_, let rect):
                total += state.pixels(in: rect) / 64
            case .drawLinearGradient(let gradient, _, _), .drawRadialGradient(let gradient, _, _, _, _):
                total += CGFloat(gradient.stopCount) + state.pixels() / 64
            case .pushTransparencyLayer, .beginSingleFill, .clipToMask, .pushFilterLayer:
                total += state.pixels() / 64
            default:
                break
            }
        }
        tiles[key] = total
        return total
    }

    /// Reading the elements again is cheap compared to what is charged when they are first drawn.
    private mutating func units(of path: CGPath, as coverage: Coverage, in state: State) -> CGFloat {
        let geometry = geometry(of: path)
        guard !geometry.bounds.isNull else { return 0 }
        let stroke = coverage.isOutline ? state.paint.stroke : nil
        let expansion = stroke?.coverage ?? 0
        let bounds = geometry.bounds.insetBy(dx: -expansion, dy: -expansion)
        var total = CGFloat(geometry.elements) / 16
        total += state.pixels(in: bounds) / CGFloat(state.paint.pixelsPerUnit(coverage))
        if geometry.hasCostlyEdges(stroke) {
            total += edgeUnits(
                of: path,
                geometry,
                bounds: bounds.applying(state.transform),
                as: coverage,
                stroke: state.paint.stroke,
                transform: state.transform,
                clip: state.clip
            )
        }
        return total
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
            let clip = deviceClipBounds
            visible = bounds.map { clip.intersection($0.applying(transform)) } ?? clip
        }
        guard !visible.isEmpty else { return 0 }
        return SVGExecution.pixelCount(visible.integral.size)
    }

    /// The bounds of the clip in device space.
    var deviceClipBounds: CGRect {
        let transform = userSpaceToDeviceSpaceTransform
        guard transform.b != 0 || transform.c != 0 else { return boundingBoxOfClipPath.applying(transform) }
        saveGState()
        defer { restoreGState() }
        concatenate(transform.inverted())
        return boundingBoxOfClipPath
    }
}
#endif
