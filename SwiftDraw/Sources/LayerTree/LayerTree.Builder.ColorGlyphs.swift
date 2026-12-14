// SwiftDraw fork • Color glyph support. See LICENSE.txt.

#if canImport(CoreText) && canImport(ImageIO)
import CoreText
import Foundation
import ImageIO
import SwiftDrawDOM
#endif

extension LayerTree.Builder {
    /// One SVG text element or XHTML label can split a repeated glyph across
    /// many runs. Cache the untransformed source, never the placement or paint.
    struct ColorGlyphCache {
        #if canImport(CoreText) && canImport(ImageIO)
        private struct Face: Hashable {
            let font: CTFont

            static func == (lhs: Self, rhs: Self) -> Bool {
                CFEqual(lhs.font, rhs.font)
            }

            func hash(into hasher: inout Hasher) {
                hasher.combine(CFHash(font))
            }
        }

        private var images = [Face: [CGGlyph: LayerTree.Image]]()
        var count: Int { images.values.reduce(0) { $0 + $1.count } }

        mutating func source(_ glyph: CGGlyph, face: CTFont) throws -> LayerTree.Image? {
            let key = Face(font: face)
            if let image = images[key]?[glyph] { return image }
            guard let image = try LayerTree.Builder.colorGlyphImage(glyph, face: face) else { return nil }
            // A font has at most 65,536 glyph IDs. Limit the retained faces too,
            // including documents that change size for every single letter.
            if images.count == 8, images[key] == nil { images.removeAll(keepingCapacity: true) }
            images[key, default: [:]][glyph] = image
            return image
        }
        #endif
    }
}

#if canImport(CoreText) && canImport(ImageIO)
extension LayerTree.Builder {
    /// Bitmap color fonts (including Apple Color Emoji) can have no monochrome outline. Preserve
    /// those glyphs as small native images in the display list. Ordinary runs stay vector paths.
    /// The caller supplies the exact face chosen by the shaper, including its size.
    func makeColorGlyphLayer(
        for run: LayerTree.GlyphRun,
        face: CTFont,
        images: inout ColorGlyphCache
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
            guard var image = try images.source(glyph, face: face) else { continue }
            guard let width = image.width, (width * run.scaleX).isFinite else {
                throw LayerTree.Error.invalid("invalid stretched color glyph width")
            }
            image.width = width * run.scaleX
            image.origin.x = image.origin.x * run.scaleX + position.x
            image.origin.y += position.y
            guard image.origin.x.isFinite, image.origin.y.isFinite else {
                throw LayerTree.Error.invalid("invalid color glyph origin")
            }
            layer.contents.append(.image(image))
        }
        return layer
    }

    private static func colorGlyphImage(_ glyph: CGGlyph, face: CTFont) throws -> LayerTree.Image? {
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
        let pixels = width * height
        // The encoded source stays in the display list. Keep the cumulative
        // charge even if the cache is full. Image decoding has its own budget.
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
        image.origin = .init(Float(x), -Float(y + CGFloat(height) / scale))
        image.width = Float(CGFloat(width) / scale)
        image.height = Float(CGFloat(height) / scale)
        image.preserveAspectRatio = .init(align: .none)
        return image
    }
}
#endif
