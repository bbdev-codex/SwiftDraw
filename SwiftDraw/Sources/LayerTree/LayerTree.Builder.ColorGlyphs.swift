// SwiftDraw • Color glyph support. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import Foundation
import ImageIO
import SwiftDrawDOM

extension LayerTree.Builder {
    /// Bitmap color fonts (including Apple Color Emoji) can have no monochrome outline. Preserve
    /// those glyphs as small native images in the display list. Ordinary runs stay vector paths.
    /// The caller supplies the exact face chosen by the shaper, including its size.
    func makeColorGlyphLayer(for run: LayerTree.GlyphRun, face: CTFont) throws -> LayerTree.Layer? {
        var images = [CGGlyph: LayerTree.Image]()
        return try makeColorGlyphLayer(for: run, face: face, images: &images)
    }

    /// Share the source bitmap when adjacent glyphs need separate transforms.
    /// The dictionary belongs to one face, size and horizontal scale.
    func makeColorGlyphLayer(
        for run: LayerTree.GlyphRun,
        face: CTFont,
        images: inout [CGGlyph: LayerTree.Image]
    ) throws -> LayerTree.Layer? {
        guard CTFontGetSymbolicTraits(face).contains(.traitColorGlyphs) else { return nil }
        guard run.positions.count == run.glyphs.count, run.scaleX.isFinite, run.scaleX > 0 else {
            throw LayerTree.Error.invalid("invalid color glyph placement")
        }
        guard SVGResourceBudget.consume(.layers, 1), SVGResourceBudget.spend(run.glyphs.count) else {
            try SVGResourceBudget.check()
            return nil
        }
        let layer = LayerTree.Layer()
        switch run.attributes.color {
        case .none: return layer
        case .rgba(_, _, _, let alpha, _), .gray(_, let alpha): layer.opacity = alpha
        }
        guard layer.opacity > 0 else { return layer }
        for (glyph, position) in zip(run.glyphs, run.positions) {
            try SVGResourceBudget.check()
            if images[glyph] == nil {
                images[glyph] = try Self.colorGlyphImage(glyph, face: face, scaleX: run.scaleX)
            }
            guard var image = images[glyph] else { continue }
            image.origin.x += position.x
            image.origin.y += position.y
            guard image.origin.x.isFinite, image.origin.y.isFinite else {
                throw LayerTree.Error.invalid("invalid color glyph origin")
            }
            layer.contents.append(.image(image))
        }
        return layer
    }

    private static func colorGlyphImage(_ glyph: CGGlyph, face: CTFont, scaleX: Float) throws -> LayerTree.Image? {
        var glyph = glyph
        let ink = CTFontGetBoundingRectsForGlyphs(face, .horizontal, &glyph, nil, 1)
        // Some clusters include a zero-ink glyph for a variation selector or a joiner.
        guard !ink.isEmpty else { return nil }
        let dimension = max(ink.width, ink.height)
        guard ink.width.isFinite, ink.height.isFinite, ink.origin.x.isFinite, ink.origin.y.isFinite,
            dimension <= 1_048_576
        else {
            throw LayerTree.Error.invalid("invalid color glyph bounds")
        }
        // Limit each transient surface, even outside checked rendering. Keep room for antialiasing.
        let scale = min(4, 1020 / dimension)
        let width = Int(ceil(ink.width * scale)) + 4
        let height = Int(ceil(ink.height * scale)) + 4
        let displayWidth = Float(CGFloat(width) / scale) * scaleX
        guard displayWidth.isFinite else { throw LayerTree.Error.invalid("invalid stretched color glyph width") }
        let pixels = width * height
        guard SVGResourceBudget.allows(.imagePixels, pixels), SVGResourceBudget.consume(.surfacePixels, pixels) else {
            try SVGResourceBudget.check()
            return nil
        }
        let x = ink.minX - 2 / scale
        let y = ink.minY - 2 / scale
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            throw LayerTree.Error.invalid("could not allocate color glyph surface")
        }
        context.scaleBy(x: scale, y: scale)
        var position = CGPoint(x: -x, y: -y)
        CTFontDrawGlyphs(face, &glyph, &position, 1, context)

        let data = NSMutableData()
        guard let bitmap = context.makeImage(),
            let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else { throw LayerTree.Error.invalid("could not create color glyph bitmap") }
        CGImageDestinationAddImage(destination, bitmap, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw LayerTree.Error.invalid("could not encode color glyph bitmap")
        }

        var image = LayerTree.Image(bitmap: .png(data as Data))
        // Core Text bounds are y-up relative to the baseline. LayerTree positions are y-down.
        image.origin = .init(Float(x) * scaleX, -Float(y + CGFloat(height) / scale))
        image.width = displayWidth
        image.height = Float(CGFloat(height) / scale)
        image.preserveAspectRatio = .init(align: .none)
        return image
    }
}
#endif
