// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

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
            if let columns = Self.wholePixels(start.x, end.x, limit: width),
                let rows = Self.wholePixels(start.y, end.y, limit: height)
            {
                repeatRows(rows, columns: columns, into: &result)
                return result
            }
        }

        // Rotated, skewed or fractional tiles. Map pixel centres back into the input
        // rectangle in user space so fractional periods do not accumulate phase drift.
        func wrap(_ value: Float, origin: Float, period: Float) -> Float {
            let offset = (value - origin).truncatingRemainder(dividingBy: period)
            return origin + (offset < 0 ? offset + period : offset)
        }

        pixels.withUnsafeBufferPointer { input in
            result.pixels.withUnsafeMutableBufferPointer { output in
                for y in 0..<height {
                    guard !Task.isCancelled else { return }
                    for x in 0..<width {
                        let user = inverse.transform(point: LayerTree.Point(Float(x) + 0.5, Float(y) + 0.5))
                        let sample = transform.transform(
                            point: LayerTree.Point(
                                wrap(user.x, origin: tile.x, period: tile.width),
                                wrap(user.y, origin: tile.y, period: tile.height)
                            )
                        )
                        guard sample.x >= 0, sample.x < Float(width), sample.y >= 0, sample.y < Float(height)
                        else { continue }
                        let source = 4 * (Int(sample.y) * width + Int(sample.x))
                        let destination = 4 * (y * width + x)
                        output[destination] = input[source]
                        output[destination + 1] = input[source + 1]
                        output[destination + 2] = input[source + 2]
                        output[destination + 3] = input[source + 3]
                    }
                }
            }
        }
        return result
    }

    private static func wholePixels(_ a: Float, _ b: Float, limit: Int) -> Range<Int>? {
        let first = (min(a, b) - 0.5).rounded(.up)
        let last = (max(a, b) - 0.5).rounded(.up)
        guard first >= 0, last <= Float(limit), first < last, abs(a - b) == last - first else { return nil }
        return Int(first)..<Int(last)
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
                    var copied = columns.count
                    while copied < width {
                        let count = min(copied, width - copied)
                        (row + 4 * copied).update(from: row, count: 4 * count)
                        copied += count
                    }
                    sourceRow += 1
                    if sourceRow == rows.upperBound { sourceRow = rows.lowerBound }
                }
            }
        }
    }
}
