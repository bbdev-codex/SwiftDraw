// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM

extension LayerTree.FilterLayer {
    /// The primitive pass count is deterministic. A linear-light blur only needs
    /// extra channel passes for mixed colors, which aren't known before drawing.
    /// Estimate those for resolution selection, but charge them only if used.
    struct FilterResources {
        var work = 0
        var pixels = 0
        var colorWork = 0.0
        var colorPixels = 0.0

        func fits(work availableWork: Int, pixels availablePixels: Int) -> Bool {
            work <= availableWork && pixels <= availablePixels
                && colorWork <= Double(availableWork - work)
                && colorPixels <= Double(availablePixels - pixels)
        }

        func reserve() -> SVGExecution.SurfaceReservation? {
            guard SVGExecution.consume(.filterWork, work) else { return nil }
            return SVGExecution.SurfaceReservation(pixels: pixels)
        }
    }

    /// Resolve the storage dimensions before allocating SourceGraphic. Keep the
    /// normal resolution when it fits. If optional vector antialiasing is too
    /// expensive, try the page grid. Further reductions require explicit opt-in.
    func storage(
        size: CGSize,
        scale: CGFloat,
        toDevice: CGAffineTransform,
        isBlurChain: Bool
    ) -> (width: Int, height: Int, scale: CGFloat, resources: FilterResources)? {
        typealias Candidate = (width: Int, height: Int, scale: CGFloat, resources: FilterResources)
        let requirements = bitmapRequirements
        func candidate(_ factor: CGFloat) -> Candidate? {
            guard let width = Int(exactly: (size.width * factor).rounded(.up)), width > 0,
                let height = Int(exactly: (size.height * factor).rounded(.up)), height > 0,
                let estimate = estimateResources(
                    width: width,
                    height: height,
                    toDevice: toDevice,
                    scale: factor,
                    isBlurChain: isBlurChain,
                    requirements: requirements
                )
            else { return nil }
            return (width, height, factor, estimate)
        }

        guard let ideal = candidate(scale) else { return nil }
        let factor = max(1, SVGExecution.current?.limits.maxFilterDownsamplingFactor ?? 1)
        let minimum = max(1 / CGFloat(factor), 1 / max(size.width, size.height))
        guard scale > minimum else { return ideal }
        let work = SVGExecution.remaining(.filterWork)
        let pixels = SVGExecution.remaining(.surfacePixels)
        func fits(_ value: Candidate) -> Bool {
            value.resources.fits(work: work, pixels: pixels)
        }
        guard !fits(ideal) else { return ideal }
        var upper = ideal
        if scale > 1 {
            guard let grid = candidate(1) else { return nil }
            if factor == 1 || fits(grid) { return grid }
            upper = grid
        }
        guard var lower = candidate(minimum) else { return nil }
        // Reserve even the smallest candidate normally. A conservative estimate
        // can overstate linear-light costs for a single color or an alpha mask.
        guard fits(lower) else { return lower }
        // Ceilings apply to integer dimensions, including shear padding. Bound
        // the search and never allocate or charge a rejected candidate.
        for _ in 0..<10 {
            guard let test = candidate((lower.scale + upper.scale) / 2) else { return nil }
            if fits(test) { lower = test } else { upper = test }
        }
        return lower
    }

    private func estimateResources(
        width: Int,
        height: Int,
        toDevice: CGAffineTransform,
        scale: CGFloat,
        isBlurChain: Bool,
        requirements: (peak: Int, needsColor: [Bool])
    ) -> FilterResources? {
        // Leave room for one shear span, its padding column and two full
        // scratch planes even for an invalid dimension supplied by a caller.
        guard max(width, height) <= Int(Int32.max / 2) else {
            _ = SVGExecution.consume(.surfacePixels, -1)
            return nil
        }
        var resources = FilterResources()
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
        let buffers = isBlurChain ? 2 : requirements.peak + 1
        var scratch: UInt64 = 0
        for (index, primitive) in primitives.enumerated() {
            var workArea = area
            let passes: Int
            switch primitive.effect {
            case .gaussianBlur(let x, let y):
                passes = 6
                var longest = max(width, height)
                var firstPlane = 0.0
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
                        firstPlane = Double(area)
                        longest = max(longest, columns + padded + 1)
                    } else {
                        scratch = max(scratch, area)
                    }
                }
                if primitive.colorInterpolation == .linearRGB, requirements.needsColor[index],
                    primitive.inputs.first != .sourceAlpha
                {
                    resources.colorWork += 18 * (firstPlane + Double(workArea))
                    resources.colorPixels = max(resources.colorPixels, Double(workArea) + 2 * Double(longest))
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
            guard !work.overflow, let cost = Int(exactly: work.partialValue), cost <= Int.max - resources.work else {
                _ = SVGExecution.consume(.filterWork, -1)
                return nil
            }
            resources.work += cost
        }
        let base = area.multipliedReportingOverflow(by: UInt64(buffers))
        let total = base.partialValue.addingReportingOverflow(scratch)
        guard !base.overflow, !total.overflow, let pixels = Int(exactly: total.partialValue) else {
            _ = SVGExecution.consume(.surfacePixels, -1)
            return nil
        }
        resources.pixels = pixels
        return resources
    }
}
#endif
