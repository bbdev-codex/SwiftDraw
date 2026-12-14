// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import CoreText
import SwiftDrawDOM

extension CGMutablePath {
    /// SwiftDraw fork change. On some OS releases Core Graphics rescans the entire
    /// destination when appending a path with a transform. Applying the transform to
    /// the incoming outline keeps the cost proportional to that glyph's complexity.
    func appendGlyph(_ outline: CGPath, applying transform: CGAffineTransform) {
        guard !outline.isEmpty else { return }
        var transform = transform
        if let placed = outline.copy(using: &transform) {
            addPath(placed)
        } else {
            addPath(outline, transform: transform)
        }
    }
}

/// Use one writer per shaped font run. Its transform maps SVG coordinates relative to the
/// glyph's baseline origin (positive y down) onto the destination, including any rotation.
struct GlyphOutlineWriter {
    private let face: CTFont
    private let skew: CGAffineTransform
    let boldOffset: CGFloat
    private var budget = GlyphOutlineBudget()

    init(face: CTFont, synthesis: LayerTree.FontSynthesis) {
        self.face = face
        self.skew = synthesis.contains(.oblique) ? String.syntheticObliqueTransform : .identity
        self.boldOffset = synthesis.contains(.bold) ? String.syntheticBoldOffset(for: face) : 0
    }

    /// A missing outline can be a space. Return false only to stop on cancellation or a budget failure.
    mutating func append(_ glyph: CGGlyph, transform: CGAffineTransform = .identity, to path: CGMutablePath) -> Bool {
        guard !Task.isCancelled else { return false }
        var skew = self.skew
        guard let outline = CTFontCreatePathForGlyph(face, glyph, &skew) else { return true }
        guard budget.charge(outline, glyph: glyph, bold: boldOffset > 0) else { return false }
        let placement = CGAffineTransform(scaleX: 1, y: -1).concatenating(transform)
        path.appendGlyph(outline, applying: placement)
        if boldOffset > 0 {
            // Offset in local coordinates so a rotated or stretched glyph carries its bold stroke with it.
            path.appendGlyph(outline, applying: placement.translatedBy(x: boldOffset, y: 0))
        }
        return true
    }
}

/// Count the path elements of each distinct glyph once per font run. Repeated appearances
/// and the second outline used to synthesize bold still grow the final path on every copy.
struct GlyphOutlineBudget {
    private var counts: [CGGlyph: Int] = [:]

    mutating func charge(_ outline: CGPath, glyph: CGGlyph, bold: Bool) -> Bool {
        guard SVGResourceBudget.current != nil else { return !Task.isCancelled }
        let count: Int
        if let cached = counts[glyph] {
            count = cached
        } else {
            var elements = 0
            outline.applyWithBlock { _ in elements += 1 }
            counts[glyph] = elements
            count = elements
        }
        let cost = count.multipliedReportingOverflow(by: bold ? 16 : 8)
        return SVGResourceBudget.spend(cost.overflow ? -1 : cost.partialValue)
    }
}
#endif
