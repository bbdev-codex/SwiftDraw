// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM

extension LayerTree.FilterLayer {
    /// Account before allocating SourceGraphic. All dimensions are at the renderer's resolved,
    /// potentially downsampled resolution. A unit of scratch space corresponds to an RGBA8 pixel.
    func reserveResources(
        width: Int,
        height: Int,
        toDevice: CGAffineTransform,
        scale: CGFloat,
        isBlurChain: Bool
    ) -> SVGExecution.SurfaceReservation? {
        let area = UInt64(width) * UInt64(height)
        let matrix = LayerTree.Transform.Matrix(
            a: Float(toDevice.a * scale),
            b: Float(-toDevice.b * scale),
            c: Float(toDevice.c * scale),
            d: Float(-toDevice.d * scale),
            tx: 0,
            ty: 0
        )
        // The blur fast path uses one offscreen and one vImage temporary. Other filters retain
        // primitive results until their last reader, with an additional offscreen for the context.
        let buffers = isBlurChain ? 2 : peakBitmapCount + 1
        var scratch: UInt64 = 0
        for primitive in primitives {
            var workArea = area
            let passes: Int
            switch primitive.effect {
            case .gaussianBlur(let x, let y):
                passes = 6
                if !isBlurChain {
                    if let shear = matrix.blurShear(x, y) {
                        // A tall, thin layer can expand substantially when its rows are sheared.
                        let columns = shear.isTransposed ? height : width
                        let rows = shear.isTransposed ? width : height
                        let extra = (abs(shear.slope) * Float(rows - 1)).rounded(.up)
                        guard let padded = Int(exactly: extra), padded <= rows else {
                            _ = SVGExecution.consume(.surfacePixels, -1)
                            return nil
                        }
                        workArea = UInt64(columns + padded + 1) * UInt64(rows)
                        scratch = max(scratch, 2 * workArea)
                    } else {
                        scratch = max(scratch, area)
                    }
                }
            case .turbulence(let noise):
                passes = 12 * max(1, min(noise.numOctaves, FilterBitmap.maxTurbulenceOctaves))
            case .convolveMatrix(let kernel):
                let grid = kernel.grid(transform: matrix, pixelScale: Float(scale))
                let expanded = kernel.kernelMatrix.count.multipliedReportingOverflow(by: grid.samplesPerTap)
                guard !expanded.overflow, expanded.partialValue <= Int.max / 12 else {
                    _ = SVGExecution.consume(.filterWork, -1)
                    return nil
                }
                passes = max(1, expanded.partialValue)
                // Each bilinear tap can introduce up to four integer offsets and weights.
                scratch = max(scratch, 12 * UInt64(passes))
            case .morphology:
                passes = 8
                scratch = max(scratch, 9 * UInt64(max(width, height)))
            case .lighting(let lighting):
                // Sobel neighbourhood and lighting model. Explicit kernel distances use
                // bilinear alpha samples at the transformed neighbourhood positions.
                passes = lighting.kernelUnitLength == nil ? 16 : 48
            case .merge:
                passes = 2 * max(1, primitive.inputs.count)
            case .displacementMap:
                // Two straight channels, a transformed vector and up to four source taps.
                passes = 8
            case .blend, .colorMatrix, .componentTransfer, .tile:
                passes = 4
            case .image, .composite:
                passes = 2
            case .passThrough, .offset, .flood:
                passes = 1
            }
            let work = workArea.multipliedReportingOverflow(by: UInt64(passes))
            let cost = work.overflow ? -1 : (Int(exactly: work.partialValue) ?? -1)
            guard SVGExecution.consume(.filterWork, cost) else { return nil }
        }
        return SVGExecution.SurfaceReservation(pixels: Int(exactly: area * UInt64(buffers) + scratch) ?? -1)
    }
}
#endif
