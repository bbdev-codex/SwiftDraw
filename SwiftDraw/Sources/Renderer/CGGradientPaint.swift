// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM

/// Keep the original gradient for normal drawing. Only translucent paint needs
/// its stops retained, and only a vector destination needs the two planes.
struct CGGradientPaint: Hashable {
    let original: CGGradient
    let stopCount: Int
    let translucent: LayerTree.Gradient?
}

extension CGProvider {
    /// Quartz shading lacks an alpha channel. Encode a common stop opacity as
    /// paint opacity so the entire gradient stays vector and no mask is needed.
    func createGradientPaint(
        from gradient: LayerTree.Gradient,
        opacity: LayerTree.Float
    ) -> (CGGradientPaint, CGFloat) {
        guard let alpha = gradient.stops.first?.alpha, alpha < 1,
            gradient.stops.dropFirst().allSatisfy({ $0.alpha == alpha })
        else { return (createGradient(from: gradient), CGFloat(opacity)) }
        return (createGradient(from: gradient.opaqueColors), CGFloat(opacity * alpha))
    }
}

extension CGRenderer {
    /// Quartz drops stop alpha from PDF shadings. Keep the colour gradient and
    /// its clip as vectors and draw the opacity ramp into a soft mask covering
    /// the visible paint. Both planes use the exact same gradient geometry.
    func draw(_ paint: CGGradientPaint, operation: (CGContext, CGGradient) -> Void) {
        guard let source = paint.translucent, !ctx.isBitmapContext else {
            operation(ctx, paint.original)
            return
        }
        guard SVGExecution.current == nil || SVGExecution.spend(8 * source.stops.count) else { return }
        let colors = CGProvider().makeGradient(source.opaqueColors)
        var components = [CGFloat]()
        components.reserveCapacity(source.stops.count * 2)
        for stop in source.stops {
            components.append(CGFloat(stop.alpha))
            components.append(1)
        }
        let offsets = source.stops.map { CGFloat($0.offset) }
        guard
            let alpha = CGGradient(
                colorSpace: CGColorSpaceCreateDeviceGray(),
                colorComponents: components,
                locations: offsets,
                count: offsets.count
            )
        else { return }
        var reservation: SVGExecution.SurfaceReservation?
        ctx.saveGState()
        defer {
            ctx.restoreGState()
            withExtendedLifetime(reservation) {}
        }
        clipToMask { pixels in
            guard SVGExecution.current != nil else { return true }
            guard SVGExecution.spend(1 + pixels / 16) else { return false }
            reservation = SVGExecution.SurfaceReservation(pixels: pixels)
            return reservation != nil
        } draw: { mask in
            operation(mask, alpha)
        }
        guard SVGExecution.current == nil || SVGExecution.spend() else { return }
        operation(ctx, colors)
    }
}

private extension LayerTree.Gradient {
    /// Called only after colour conversion and stop-opacity have been resolved.
    var opaqueColors: Self {
        let colors = stops.map { stop -> Stop in
            let color: LayerTree.Color
            switch stop.color {
            case .none: color = .gray(white: 0, a: 1)
            case .gray(let white, _): color = .gray(white: white, a: 1)
            case .rgba(let r, let g, let b, _, let space): color = .rgba(r: r, g: g, b: b, a: 1, space: space)
            }
            return Stop(offset: stop.offset, color: color, opacity: 1)
        }
        return Self(stops: colors, interpolation: interpolation)
    }
}

private extension LayerTree.Gradient.Stop {
    var alpha: LayerTree.Float {
        switch color {
        case .none: 0
        case .gray(_, let a), .rgba(_, _, _, let a, _): a
        }
    }
}
#endif
