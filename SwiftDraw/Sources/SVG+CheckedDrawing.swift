// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
public import CoreGraphics
import SwiftDrawDOM

public extension SVG {
    enum DrawingError: Error, Equatable, Sendable {
        case invalidViewport
    }
}

public extension CGContext {
    /// Draws into an existing bitmap, PDF or other Core Graphics context. The artwork is clipped to the
    /// destination. Cancellation or a limit error restores the graphics state but may leave some pixels
    /// painted. Draw into an unpublished destination and discard it on failure.
    /// For PDF export, prefer SVG.pdfData(size:limits:maxBytes:) so checks include deferred page callbacks.
    func draw(_ svg: SVG, in rect: CGRect? = nil, limits: SVG.Limits) throws {
        try SVGExecution.run(limits: limits) {
            try drawWithinBudget(svg, in: rect)
        }
    }
}

extension CGContext {
    /// The calling operation owns the budget until this context has finished using its drawing callbacks.
    func drawWithinBudget(_ svg: SVG, in rect: CGRect?) throws {
        let target = rect ?? CGRect(origin: .zero, size: svg.size)
        guard target.size.width > 0, target.size.height > 0,
            target.minX.isFinite, target.minY.isFinite, target.maxX.isFinite, target.maxY.isFinite,
            svg.size.width.isFinite, svg.size.height.isFinite,
            svg.size.width > 0, svg.size.height > 0,
            (target.width / svg.size.width).isFinite, (target.height / svg.size.height).isFinite
        else { throw SVG.DrawingError.invalidViewport }

        let visible = target.intersection(boundingBoxOfClipPath)
        guard !visible.isNull, !visible.isEmpty else { return }
        let device = visible.applying(userSpaceToDeviceSpaceTransform).integral
        try SVGExecution.charge(.outputPixels, SVGExecution.pixelCount(device.size))

        let savedPath = path
        saveGState()
        beginPath()
        defer {
            restoreGState()
            beginPath()
            if let savedPath { addPath(savedPath) }
        }
        clip(to: target)
        draw(svg, in: target, baseCTM: nil)
    }
}

extension SVGExecution {
    /// The budget treats a negative charge as an overflow, even for an Int.max ceiling.
    static func pixelCount(_ size: CGSize) -> Int {
        guard let width = Int(exactly: size.width.rounded(.up)), width >= 0,
            let height = Int(exactly: size.height.rounded(.up)), height >= 0
        else { return -1 }
        let product = width.multipliedReportingOverflow(by: height)
        return product.overflow ? -1 : product.partialValue
    }
}
#endif
