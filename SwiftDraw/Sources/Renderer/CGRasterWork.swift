// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation

/// Estimates the edges Core Graphics visits to antialias a path.
///
/// The rasterizer sorts the edges that start on each row of pixels, one by one. Then it sweeps down
/// the path, and walks the active edges each time one of them starts, ends or crosses another. A few
/// thousand overlapping curves can take minutes, though the path is short and covers few pixels:
/// neither its length nor its area reveals the cost.
///
/// The visible part of the path is divided into horizontal bands, and both products are formed in
/// each band. Crossings are those expected from edges spread evenly around their mean. The second
/// product hardly depends on the scale, so it also holds for a PDF page drawn at another size.
struct CGRasterWork {

    /// A stroke is filled as the sides of each line or curve, with an end at each join and dash.
    struct Outline {
        var width: CGFloat
        var hasRoundCaps: Bool
        var dashesPerUnit: CGFloat
    }

    /// Visits charged as one unit of work. A visit takes 2 to 16 ns, so a unit is about a microsecond.
    static let visitsPerUnit: CGFloat = 128

    /// Core Graphics strokes a polyline with more lines than this one line at a time.
    static let maxWholeLines: CGFloat = 256

    /// Edges end on a fraction of a pixel. Those that end at one height are handled together.
    private static let heightsPerPixel: CGFloat = 64

    private struct Band {
        var active: CGFloat = 0
        var travel: CGFloat = 0
        var position: CGFloat = 0
        var squares: CGFloat = 0
        /// The ends of all edges.
        var events: CGFloat = 0
        /// Those of lines and curves, with a hash of their heights.
        var corners: CGFloat = 0
        var heights: UInt64 = 0
    }

    private var bands = [Band]()
    private var clip = CGRect.null
    private var height: CGFloat = 1

    /// - Parameters:
    ///   - bounds: the painted bounds in device space
    ///   - clip: the part of device space that is visible
    ///   - outline: the stroke in device space, or nil for a fill
    mutating func estimate(
        _ path: CGPath,
        elements: Int,
        bounds: CGRect,
        clip: CGRect,
        transform: CGAffineTransform,
        outline: Outline?
    ) -> CGFloat {
        let visible = bounds.intersection(clip)
        guard !visible.isEmpty, visible.height.isFinite, visible.width.isFinite else { return 0 }
        let count = Int(min(CGFloat(min(256, max(8, elements / 4))), max(1, visible.height.rounded(.up))))
        bands.removeAll(keepingCapacity: true)
        bands.append(contentsOf: repeatElement(Band(), count: count))
        self.clip = visible
        height = max(visible.height, 1) / CGFloat(count)

        var current = CGPoint.zero
        var start = CGPoint.zero
        path.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                // a fill closes each subpath
                if outline == nil { add(from: current, to: start, nil) }
                current = points[0].applying(transform)
                start = current
            case .addLineToPoint:
                let end = points[0].applying(transform)
                add(from: current, to: end, outline)
                current = end
            case .addQuadCurveToPoint:
                let control = points[0].applying(transform)
                let end = points[1].applying(transform)
                let pieces = Self.pieces(current.distance(to: control) + control.distance(to: end)) / 2
                add(from: current, to: control, pieces: pieces, isEnd: false, outline)
                add(from: control, to: end, pieces: pieces, outline)
                current = end
            case .addCurveToPoint:
                let first = points[0].applying(transform)
                let second = points[1].applying(transform)
                let end = points[2].applying(transform)
                let hull = current.distance(to: first) + first.distance(to: second) + second.distance(to: end)
                let pieces = Self.pieces(hull) / 3
                add(from: current, to: first, pieces: pieces, isEnd: false, outline)
                add(from: first, to: second, pieces: pieces, isEnd: false, outline)
                add(from: second, to: end, pieces: pieces, outline)
                current = end
            case .closeSubpath:
                add(from: current, to: start, outline)
                current = start
            @unknown default:
                break
            }
        }
        if outline == nil { add(from: current, to: start, nil) }
        return bands.reduce(0) { $0 + visits($1) }
    }

    /// The cost of lines that are stroked one at a time, in the same visits.
    static func linesEstimate(
        _ path: CGPath,
        bounds: CGRect,
        clip: CGRect,
        transform: CGAffineTransform,
        outline: Outline
    ) -> CGFloat {
        let visible = bounds.intersection(clip)
        guard !visible.isEmpty, visible.height.isFinite, visible.width.isFinite else { return 0 }
        let reach = visible.insetBy(dx: -outline.width, dy: -outline.width)
        let perDash: CGFloat = outline.hasRoundCaps ? 2048 : 512
        var current = CGPoint.zero
        var start = CGPoint.zero
        var total: CGFloat = 0

        func add(to end: CGPoint) {
            defer { current = end }
            let width = abs(end.x - current.x)
            let height = abs(end.y - current.y)
            let box = CGRect(x: min(current.x, end.x), y: min(current.y, end.y), width: width, height: height)
            guard box.minX <= reach.maxX, box.maxX >= reach.minX, box.minY <= reach.maxY, box.maxY >= reach.minY
            else { return }
            // a slanted line covers parts of pixels along each side
            total += 512 + 128 * min(128, width, height)
            total += perDash * current.distance(to: end) * outline.dashesPerUnit
        }
        path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint:
                current = element.pointee.points[0].applying(transform)
                start = current
            case .addLineToPoint:
                add(to: element.pointee.points[0].applying(transform))
            case .closeSubpath:
                add(to: start)
            default:
                break
            }
        }
        return total
    }

    private func visits(_ band: Band) -> CGFloat {
        guard band.active > 0 else { return 0 }
        // the number of heights that is expected to set this many of the 64 bits
        let unset = max(0.5, CGFloat(64 - band.heights.nonzeroBitCount))
        let heights = max(1, 64 * log(64 / unset))
        let distinct = band.events * min(1, heights / max(1, band.corners))

        let mean = band.position / band.active
        let variance = max(0, band.squares / band.active - mean * mean)
        // the width of an even distribution with this variance, at least one pixel
        let spread = max(1, (12 * variance).squareRoot())
        let crossings = band.travel * band.active / (2 * spread)

        let starts = band.events / 2
        return (distinct + crossings) * band.active + starts * starts / (2 * min(height, heights))
    }

    /// Lines a curve is flattened into. A circle 8 pixels wide becomes 26, one 400 pixels wide 180.
    private static func pieces(_ length: CGFloat) -> CGFloat {
        max(1, (6 * min(length, 4096)).squareRoot())
    }

    /// Adds a line, or one leg of the control polygon of a curve that is flattened into `pieces`.
    private mutating func add(
        from a: CGPoint,
        to b: CGPoint,
        pieces: CGFloat = 1,
        isEnd: Bool = true,
        _ outline: Outline?
    ) {
        let (low, high) = a.y <= b.y ? (a, b) : (b, a)
        let sides: CGFloat = outline == nil ? 1 : 2
        spread(low, high, edges: sides, travel: abs(b.x - a.x), pieces: pieces)

        guard let outline else { return }
        let length = a.distance(to: b)
        guard length > 0, length.isFinite else { return }
        let run = outline.width * abs(b.y - a.y) / length
        let rise = outline.width * abs(b.x - a.x) / length
        if isEnd { spread(low, high, rise: rise, edges: 2, travel: run) }

        let dashes = length * outline.dashesPerUnit
        guard dashes > 0 else { return }
        spread(
            low,
            high,
            rise: outline.hasRoundCaps ? outline.width : rise,
            edges: 2 * dashes,
            travel: outline.hasRoundCaps ? outline.width : run,
            pieces: outline.hasRoundCaps ? Self.pieces(outline.width) : 1,
            heights: min(dashes, 1 + (high.y - low.y) * Self.heightsPerPixel)
        )
    }

    /// Shares edges between the bands they cross.
    ///
    /// - Parameters:
    ///   - low: the upper end of the line that holds the centers of the edges
    ///   - high: its lower end
    ///   - rise: the height of each edge, or nil for edges that follow the line
    ///   - edges: the number of edges
    ///   - travel: the horizontal distance each one covers
    ///   - pieces: the lines each one is flattened into
    ///   - heights: the number of heights where dashes end. Other edges end at both ends of the line.
    private mutating func spread(
        _ low: CGPoint,
        _ high: CGPoint,
        rise: CGFloat? = nil,
        edges: CGFloat,
        travel: CGFloat,
        pieces: CGFloat = 1,
        heights: CGFloat? = nil
    ) {
        let half = (rise ?? 0) / 2
        let climb = high.y - low.y
        let first = low.y - half
        let extent = climb + 2 * half
        // a horizontal edge is never active, and everything outside the clip is culled
        guard (rise ?? extent) * Self.heightsPerPixel > 1, first < clip.maxY, first + extent > clip.minY,
            min(low.x, high.x) < clip.maxX, max(low.x, high.x) > clip.minX
        else { return }
        let active = rise.map { edges * $0 / extent } ?? edges
        let last = CGFloat(bands.count - 1)
        let start = Int(max(0, min(last, (first - clip.minY) / height)))
        let end = Int(max(0, min(last, (first + extent - clip.minY) / height)))
        for index in start...end {
            let top = clip.minY + CGFloat(index) * height
            let from = max(first, top)
            let to = min(first + extent, top + height)
            guard to > from else { continue }
            // the part of the line whose edges reach into this band
            var left = low.x
            var right = high.x
            if climb > 0 {
                let slope = (high.x - low.x) / climb
                left += slope * max(0, from - half - low.y)
                right -= slope * max(0, high.y - to - half)
            }
            guard min(left, right) <= clip.maxX, max(left, right) >= clip.minX else { continue }
            let share = (to - from) / extent
            let weight = active * (to - from) / height
            let x = (left + right) / 2
            bands[index].active += weight
            bands[index].travel += edges * min(travel * share, 2 * clip.width)
            bands[index].position += weight * x
            bands[index].squares += weight * (x * x + (right - left) * (right - left) / 12)
            bands[index].events += 2 * (heights ?? edges) * (pieces - 1) * share
            if let heights {
                bands[index].events += 2 * heights * share
            }
        }
        if heights == nil {
            for (index, height) in [(start, first), (end, first + extent)] {
                bands[index].events += edges
                bands[index].corners += edges
                bands[index].heights |= Self.bit(height)
            }
        }
    }

    private static func bit(_ height: CGFloat) -> UInt64 {
        // multiply to scatter neighboring heights over the bits
        let step = UInt64(bitPattern: Int64(max(-1e15, min(1e15, height * heightsPerPixel))))
        return 1 << ((step &* 0x9E37_79B9_7F4A_7C15) >> 58)
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        ((other.x - x) * (other.x - x) + (other.y - y) * (other.y - y)).squareRoot()
    }
}
#endif
