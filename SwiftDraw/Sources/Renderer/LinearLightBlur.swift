// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import SwiftDrawDOM

/// Filter Effects 1 §§9.14 and 10. The alpha and colour channels must be blurred in
/// premultiplied linear light. Quantizing to linear RGBA8 first loses dark colours.
/// Keep the blurred alpha plane and process one colour plane at a time at Float precision.
struct LinearLightBlur {
    let data: UnsafeMutableRawPointer
    let width: Int
    let height: Int
    let bytesPerRow: Int

    /// Blurring a single straight colour only changes coverage. Keep the accelerated byte
    /// path for SourceAlpha, drop shadows and flat fills, even with antialiased edges.
    func needsColorMixing() -> Bool {
        var first: UInt32 = 0
        for y in 0..<height {
            guard !Task.isCancelled else { return false }
            let row = data + y * bytesPerRow
            var x = 0
            while x < width {
                let pixel = UInt32(littleEndian: row.loadUnaligned(fromByteOffset: x * 4, as: UInt32.self))
                x += 1
                if pixel == first || pixel == 0 { continue }
                if first == 0 {
                    first = pixel
                    continue
                }
                let a = first >> 24
                let b = pixel >> 24
                if (pixel & 255) * a != (first & 255) * b
                    || ((pixel >> 8) & 255) * a != ((first >> 8) & 255) * b
                    || ((pixel >> 16) & 255) * a != ((first >> 16) & 255) * b
                {
                    return true
                }
            }
        }
        return false
    }

    func apply(horizontal: [Int], vertical: [Int]) {
        let area = width.multipliedReportingOverflow(by: height)
        guard width > 0, height > 0, !area.overflow, area.partialValue <= Int.max / 24 else { return }
        let count = area.partialValue
        let longest = max(width, height)
        // The filter layer already reserved one RGBA8 scratch surface and six passes. A mixed
        // colour input needs one further plane, two scanlines and six passes per extra channel.
        var extra: SVGExecution.SurfaceReservation?
        if SVGExecution.current != nil {
            guard SVGExecution.consume(.filterWork, 18 * count) else { return }
            extra = SVGExecution.SurfaceReservation(pixels: count + 2 * longest)
            guard extra != nil else { return }
        }
        defer { withExtendedLifetime(extra) {} }
        let capacity = 2 * count + 2 * longest
        guard let raw = calloc(capacity, MemoryLayout<Float>.stride) else {
            _ = SVGExecution.consume(.surfacePixels, -1)
            return
        }
        defer { free(raw) }
        let alpha = raw.bindMemory(to: Float.self, capacity: capacity)
        let component = alpha + count
        let scratch = component + count
        let decoding = FilterBitmap.linearTable
        let encoding = FilterBitmap.encodingTable
        let pixels = data.assumingMemoryBound(to: UInt8.self)

        for channel in [3, 0, 1, 2] {
            let plane = channel == 3 ? alpha : component
            for y in 0..<height {
                guard !Task.isCancelled else { return }
                let source = pixels + y * bytesPerRow
                let destination = plane + y * width
                var x = 0
                while x < width {
                    let a = Int(source[4 * x + 3])
                    if channel == 3 || a == 0 {
                        destination[x] = Float(a)
                    } else {
                        let value = Int(source[4 * x + channel])
                        destination[x] = FilterBitmap.decode(value, a, decoding) * Float(a)
                    }
                    x += 1
                }
            }
            if horizontal.contains(where: { $0 > 1 }) {
                for y in 0..<height {
                    guard !Task.isCancelled else { return }
                    Self.blurLine(plane + y * width, length: width, stride: 1, boxes: horizontal, scratch: scratch)
                }
            }
            if vertical.contains(where: { $0 > 1 }) {
                for x in 0..<width {
                    guard !Task.isCancelled else { return }
                    Self.blurLine(plane + x, length: height, stride: width, boxes: vertical, scratch: scratch)
                }
            }
            guard channel != 3 else { continue }
            for y in 0..<height {
                guard !Task.isCancelled else { return }
                let row = pixels + y * bytesPerRow
                var x = 0
                while x < width {
                    let index = y * width + x
                    let a = alpha[index]
                    let value = a < 0.5 ? 0 : FilterBitmap.encode(component[index] / a, encoding) * a
                    row[x * 4 + channel] = UInt8(clamping: Int(value + 0.5))
                    // All source alpha reads are complete when writing the blue channel.
                    if channel == 2 { row[x * 4 + 3] = UInt8(clamping: Int(a + 0.5)) }
                    x += 1
                }
            }
        }
    }

    // Three separable sliding sums. Work is linear in the line length even for enormous deviations.
    // Pixels outside the line are transparent, so each sum uses the full requested denominator.
    private static func blurLine(
        _ line: UnsafeMutablePointer<Float>,
        length: Int,
        stride: Int,
        boxes: [Int],
        scratch: UnsafeMutablePointer<Float>
    ) {
        var source = scratch
        var destination = scratch + length
        var index = 0
        while index < length {
            source[index] = line[index * stride]
            index += 1
        }
        for size in boxes where size > 1 {
            let radius = min(size / 2, length - 1)
            let inverse = 1 / Double(size)
            var sum = 0.0
            index = 0
            while index < radius {
                sum += Double(source[index])
                index += 1
            }
            index = 0
            while index < length {
                if index + radius < length { sum += Double(source[index + radius]) }
                if index > radius { sum -= Double(source[index - radius - 1]) }
                destination[index] = Float(sum * inverse)
                index += 1
            }
            swap(&source, &destination)
        }
        index = 0
        while index < length {
            line[index * stride] = source[index]
            index += 1
        }
    }
}
#endif
