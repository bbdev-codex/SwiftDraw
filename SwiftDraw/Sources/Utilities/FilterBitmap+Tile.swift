// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension FilterBitmap {
    /// Filter Effects 1 §9.20. The input's top left anchors the lattice regardless of
    /// the destination subregion or the current clip. Work depends on the bitmap area
    /// alone, even for tile dimensions much smaller than a pixel.
    func tiled(from tile: LayerTree.Rect, transform: LayerTree.Transform.Matrix) -> FilterBitmap {
        var result = FilterBitmap(width: width, height: height)
        guard tile.width > 0, tile.height > 0, let inverse = transform.invertedMatrix() else { return result }

        if (transform.b == 0 && transform.c == 0) || (transform.a == 0 && transform.d == 0) {
            let start = transform.transform(point: tile.origin)
            let end = transform.transform(point: LayerTree.Point(tile.maxX, tile.maxY))
            if let columns = TileAxis(start.x, end.x, limit: width),
                let rows = TileAxis(start.y, end.y, limit: height)
            {
                if columns.integral && rows.integral {
                    repeatRows(rows.cells, columns: columns.cells, into: &result)
                } else if SVGResourceBudget.consume(.filterWork, pixels.count) {
                    repeatInterpolated(rows, columns: columns, into: &result)
                }
                return result
            }
        }

        // Four user-space membership tests plus premultiplied interpolation. No auxiliary
        // bitmap, per-row table or per-copy loop is needed even for very small periods.
        let cost = pixels.count.multipliedReportingOverflow(by: 3)
        guard SVGResourceBudget.consume(.filterWork, cost.overflow ? -1 : cost.partialValue) else { return result }
        repeatTransformed(tile, transform: transform, inverse: inverse, into: &result)
        return result
    }

    /// Only pixel centres inside a primitive's subregion survive its clip. A fractional
    /// period can map a destination sample into a cell whose centre was clipped away.
    /// Sample the surviving cells and extend them up to the true edge of the period.
    private struct TileAxis {
        let origin: Double
        let period: Double
        let cells: Range<Int>
        var integral: Bool { period == Double(cells.count) }

        init?(_ a: Float, _ b: Float, limit: Int) {
            let origin = min(a, b)
            let end = max(a, b)
            guard a.isFinite, b.isFinite,
                let first = Int(exactly: (origin - 0.5).rounded(.up)),
                let past = Int(exactly: (end - 0.5).rounded(.up)),
                first >= 0, past <= limit, first < past
            else { return nil }
            self.origin = Double(origin)
            self.period = Double(abs(b - a))
            self.cells = first..<past
        }

        /// Two cells and the weight of the second in 8-bit fixed point.
        func sample(_ pixel: Int) -> (first: Int, second: Int, weight: Int) {
            let first = cells.lowerBound
            let last = cells.upperBound - 1
            guard first < last else { return (first, first, 0) }
            let phase = (Double(pixel) + 0.5 - origin).truncatingRemainder(dividingBy: period)
            let local = phase < 0 ? phase + period : phase
            let position = origin + local - 0.5

            // At the seam share a single pixel's coverage between adjacent tiles.
            // Keep centres that already belonged to the source unchanged.
            if position < Double(first) {
                let support = min(0.5, Double(first) + 0.5 - origin)
                let weight = local < support ? 128 * (1 - local / support) : 0
                return (first, last, Int(weight.rounded()))
            }
            if position > Double(last) {
                let support = min(0.5, origin + period - Double(last) - 0.5)
                let remaining = period - local
                let weight = remaining < support ? 128 * (1 - remaining / support) : 0
                return (last, first, Int(weight.rounded()))
            }
            let index = Int(position)
            let weight = Int(((position - Double(index)) * 256).rounded())
            return (index, min(index + 1, last), weight)
        }
    }

    private func repeatInterpolated(_ rows: TileAxis, columns: TileAxis, into result: inout FilterBitmap) {
        let seedWidth = Self.phaseLength(for: columns.period, limit: width)
        let seedHeight = Self.phaseLength(for: rows.period, limit: height)
        pixels.withUnsafeBufferPointer { input in
            result.pixels.withUnsafeMutableBufferPointer { output in
                for y in 0..<seedHeight {
                    guard !Task.isCancelled else { return }
                    let row = rows.sample(y)
                    let upper = row.first * width
                    let lower = row.second * width
                    for x in 0..<seedWidth {
                        let column = columns.sample(x)
                        let a = (upper + column.first) * 4
                        let b = (upper + column.second) * 4
                        let c = (lower + column.first) * 4
                        let d = (lower + column.second) * 4
                        let target = (y * width + x) * 4
                        for channel in 0..<4 {
                            let top =
                                Int(input[a + channel]) * (256 - column.weight)
                                + Int(input[b + channel]) * column.weight
                            let bottom =
                                Int(input[c + channel]) * (256 - column.weight)
                                + Int(input[d + channel]) * column.weight
                            let value = top * (256 - row.weight) + bottom * row.weight
                            output[target + channel] = UInt8((value + 32768) >> 16)
                        }
                    }
                }
            }
        }
        result.expandSeed(width: seedWidth, height: seedHeight)
    }

    private func repeatTransformed(
        _ tile: LayerTree.Rect,
        transform: LayerTree.Transform.Matrix,
        inverse: LayerTree.Transform.Matrix,
        into result: inout FilterBitmap
    ) {
        func wrap(_ value: Float, origin: Float, period: Float) -> Float {
            let offset = (value - origin).truncatingRemainder(dividingBy: period)
            return origin + (offset < 0 ? offset + period : offset)
        }

        // A horizontal shear still repeats exactly along rows, a vertical shear along columns.
        let seedWidth =
            transform.b == 0 ? Self.phaseLength(for: Double(abs(transform.a * tile.width)), limit: width) : width
        let seedHeight =
            transform.c == 0 ? Self.phaseLength(for: Double(abs(transform.d * tile.height)), limit: height) : height
        pixels.withUnsafeBufferPointer { input in
            result.pixels.withUnsafeMutableBufferPointer { output in
                for y in 0..<seedHeight {
                    guard !Task.isCancelled else { return }
                    for x in 0..<seedWidth {
                        let user = inverse.transform(point: LayerTree.Point(Float(x) + 0.5, Float(y) + 0.5))
                        let sample = transform.transform(
                            point: LayerTree.Point(
                                wrap(user.x, origin: tile.x, period: tile.width),
                                wrap(user.y, origin: tile.y, period: tile.height)
                            )
                        )
                        guard sample.x >= 0, sample.x < Float(width), sample.y >= 0, sample.y < Float(height)
                        else { continue }
                        let left = Int((sample.x - 0.5).rounded(.down))
                        let top = Int((sample.y - 0.5).rounded(.down))
                        let wx = Int(((sample.x - 0.5 - Float(left)) * 256).rounded())
                        let wy = Int(((sample.y - 0.5 - Float(top)) * 256).rounded())
                        var total = 0
                        var red = 0, green = 0, blue = 0, alpha = 0
                        // Normalise only over centres inside the transformed tile. A clipped
                        // neighbour carries no information about this tile's edge colour.
                        for tap in 0..<4 {
                            let column = left + (tap & 1)
                            let row = top + (tap >> 1)
                            let weight = (column == left ? 256 - wx : wx) * (row == top ? 256 - wy : wy)
                            guard weight > 0, column >= 0, column < width, row >= 0, row < height else { continue }
                            let point = inverse.transform(point: .init(Float(column) + 0.5, Float(row) + 0.5))
                            guard point.x >= tile.minX, point.x < tile.maxX,
                                point.y >= tile.minY, point.y < tile.maxY
                            else { continue }
                            let source = 4 * (row * width + column)
                            total += weight
                            red += Int(input[source]) * weight
                            green += Int(input[source + 1]) * weight
                            blue += Int(input[source + 2]) * weight
                            alpha += Int(input[source + 3]) * weight
                        }
                        guard total > 0 else { continue }
                        let target = 4 * (y * width + x)
                        output[target] = UInt8((red + total / 2) / total)
                        output[target + 1] = UInt8((green + total / 2) / total)
                        output[target + 2] = UInt8((blue + total / 2) / total)
                        output[target + 3] = UInt8((alpha + total / 2) / total)
                    }
                }
            }
        }
        result.expandSeed(width: seedWidth, height: seedHeight)
    }

    /// A 7.5-pixel period returns to the same phase every 15 pixels. Only reuse a
    /// span that lands exactly on the pixel grid. Other periods sample the entire axis.
    private static func phaseLength(for period: Double, limit: Int) -> Int {
        guard period >= 1 else { return limit }
        var span = period
        while span < Double(limit) {
            if let count = Int(exactly: span) { return count }
            span *= 2
        }
        return limit
    }

    private mutating func expandSeed(width columns: Int, height rows: Int) {
        guard columns < width || rows < height else { return }
        let rowBytes = width * 4
        pixels.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            if columns * 4 < rowBytes {
                for y in 0..<rows {
                    guard !Task.isCancelled else { return }
                    Self.repeatPrefix(base + rowBytes * y, length: columns * 4, until: rowBytes)
                }
            }
            Self.repeatPrefix(base, length: rows * rowBytes, until: buffer.count)
        }
    }

    private static func repeatPrefix(_ bytes: UnsafeMutablePointer<UInt8>, length: Int, until end: Int) {
        guard length > 0 else { return }
        var copied = length
        while copied < end, !Task.isCancelled {
            let count = min(copied, end - copied)
            (bytes + copied).update(from: bytes, count: count)
            copied += count
        }
    }

    // Repeat integral, axis-aligned tiles with contiguous copies. Seed one period in the
    // right phase and then double the copied span until the destination row is full.
    private func repeatRows(_ rows: Range<Int>, columns: Range<Int>, into result: inout FilterBitmap) {
        func phase(_ range: Range<Int>) -> Int {
            (range.count - range.lowerBound % range.count) % range.count
        }
        let offset = phase(columns)
        let tail = columns.count - offset
        var sourceRow = rows.lowerBound + phase(rows)
        pixels.withUnsafeBufferPointer { input in
            result.pixels.withUnsafeMutableBufferPointer { output in
                guard let source = input.baseAddress, let destination = output.baseAddress else { return }
                for y in 0..<height {
                    guard !Task.isCancelled else { return }
                    let tile = source + 4 * (sourceRow * width + columns.lowerBound)
                    let row = destination + 4 * y * width
                    row.update(from: tile + 4 * offset, count: 4 * tail)
                    (row + 4 * tail).update(from: tile, count: 4 * offset)
                    Self.repeatPrefix(row, length: columns.count * 4, until: width * 4)
                    sourceRow += 1
                    if sourceRow == rows.upperBound { sourceRow = rows.lowerBound }
                }
            }
        }
    }
}
