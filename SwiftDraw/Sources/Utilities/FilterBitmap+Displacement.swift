// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension FilterBitmap {
    /// Filter Effects 1 §9.11. Each output pixel reads a source location offset by
    /// the selected straight channels of the map. A positive offset moves the image
    /// in the opposite direction. The source stays premultiplied in its own encoding.
    func displaced(
        by map: FilterBitmap,
        scale: LayerTree.Size,
        x: DOM.Filter.Channel,
        y: DOM.Filter.Channel,
        transform: LayerTree.Transform.Matrix,
        linear: Bool
    ) -> FilterBitmap {
        guard scale.width != 0 || scale.height != 0 else { return self }
        guard width == map.width, height == map.height, width > 0, height > 0 else {
            return FilterBitmap(width: width, height: height)
        }
        let field = Displacement(scale: scale, x: x, y: y, transform: transform, linear: linear)
        return map.pixels.withUnsafeBufferPointer { values in
            guard let base = values.baseAddress else { return self }
            let first = field.vector(at: base)
            // Flat maps such as feFlood reduce to an offset. The scan stops at the first
            // different RGBA pixel. It also avoids a per-pixel conversion of flat colours.
            let raw = UnsafeRawPointer(base)
            let key = raw.loadUnaligned(as: UInt32.self)
            var index = 4
            while index < values.count {
                if index.isMultiple(of: 65_536), Task.isCancelled { return self }
                if raw.loadUnaligned(fromByteOffset: index, as: UInt32.self) != key {
                    return displaced(by: field, values: base)
                }
                index += 4
            }
            return Self.offset(self, dx: -Float(first.x), dy: -Float(first.y))
        }
    }

    private struct Displacement {
        let column: Int
        let row: Int
        let ax, ay, bx, by: Double
        let decoding: UnsafePointer<Float>?

        init(
            scale: LayerTree.Size,
            x: DOM.Filter.Channel,
            y: DOM.Filter.Channel,
            transform: LayerTree.Transform.Matrix,
            linear: Bool
        ) {
            func index(_ channel: DOM.Filter.Channel) -> Int {
                switch channel {
                case .red: 0
                case .green: 1
                case .blue: 2
                case .alpha: 3
                }
            }
            self.column = index(x)
            self.row = index(y)
            // The product of two finite Float values may exceed the Float range.
            self.ax = Double(transform.a) * Double(scale.width)
            self.ay = Double(transform.b) * Double(scale.width)
            self.bx = Double(transform.c) * Double(scale.height)
            self.by = Double(transform.d) * Double(scale.height)
            self.decoding = linear ? FilterBitmap.linearTable : nil
        }

        func vector(at map: UnsafePointer<UInt8>) -> (x: Double, y: Double) {
            let alpha = Int(map[3])
            func channel(_ index: Int) -> Double {
                if index == 3 { return Double(alpha) / 255 }
                guard alpha > 0 else { return 0 }
                let value = Int(map[index])
                if let decoding { return Double(FilterBitmap.decode(value, alpha, decoding)) }
                return Double(min(value, alpha)) / Double(alpha)
            }
            let u = channel(column) - 0.5
            let v = column == row ? u : channel(row) - 0.5
            return (ax * u + bx * v, ay * u + by * v)
        }
    }

    private func displaced(by field: Displacement, values: UnsafePointer<UInt8>) -> FilterBitmap {
        var result = FilterBitmap(width: width, height: height)
        pixels.withUnsafeBufferPointer { input in
            result.pixels.withUnsafeMutableBufferPointer { output in
                guard let source = input.baseAddress, let destination = output.baseAddress else { return }
                for y in 0..<height {
                    guard !Task.isCancelled else { return }
                    for x in 0..<width {
                        let offset = 4 * (y * width + x)
                        let vector = field.vector(at: values + offset)
                        let u = Double(x) + vector.x
                        let v = Double(y) + vector.y
                        // Outside samples are transparent. Range checks precede all integer
                        // conversions, including for very large scales and matrix products.
                        guard u > -1, u < Double(width), v > -1, v < Double(height) else { continue }
                        let left = Int(u.rounded(.down))
                        let top = Int(v.rounded(.down))
                        let wx = Int(((u - Double(left)) * 256).rounded())
                        let wy = Int(((v - Double(top)) * 256).rounded())
                        if wx == 0, wy == 0 {
                            if left >= 0, top >= 0 {
                                (destination + offset).update(from: source + 4 * (top * width + left), count: 4)
                            }
                            continue
                        }
                        let a = top >= 0 && left >= 0 ? 4 * (top * width + left) : -1
                        let b = top >= 0 && left + 1 < width ? 4 * (top * width + left + 1) : -1
                        let c = top + 1 < height && left >= 0 ? 4 * ((top + 1) * width + left) : -1
                        let d = top + 1 < height && left + 1 < width ? 4 * ((top + 1) * width + left + 1) : -1
                        for channel in 0..<4 {
                            var sum = 0
                            if a >= 0 { sum += Int(source[a + channel]) * (256 - wx) * (256 - wy) }
                            if b >= 0 { sum += Int(source[b + channel]) * wx * (256 - wy) }
                            if c >= 0 { sum += Int(source[c + channel]) * (256 - wx) * wy }
                            if d >= 0 { sum += Int(source[d + channel]) * wx * wy }
                            destination[offset + channel] = UInt8((sum + 32768) >> 16)
                        }
                    }
                }
            }
        }
        return result
    }
}
