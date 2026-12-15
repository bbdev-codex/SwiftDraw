// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import ImageIO
import SwiftDrawDOM

extension LayerTree.Image.Bitmap {
    /// Restrict the decoder to known raster containers. In particular, never dispatch an embedded
    /// document to an AppKit or UIKit image representation chosen from its content.
    func makeCGImage() -> CGImage? {
        if SVGExecution.current == nil {
            return try? SVGExecution.run(limits: .default) { makeCGImage() }
        }
        guard let raster = metadata() else { return nil }
        return raster.decode()
    }

    /// A context paint may need the viewport of a sibling image. Inspect its
    /// first frame with the usual type checks, without requesting its pixels.
    func intrinsicSize() -> LayerTree.Size? {
        guard let raster = metadata() else { return nil }
        return .init(raster.width, raster.height)
    }

    fileprivate struct Metadata {
        let source: CGImageSource
        let options: CFDictionary
        let width: Int
        let height: Int
        let depth: Int
    }

    private func metadata() -> Metadata? {
        let data: Data
        let mime: String
        switch self {
        case .png(let bytes):
            mime = "image/png"
            data = bytes
        case .jpeg(let bytes):
            mime = "image/jpeg"
            data = bytes
        case .gif(let bytes):
            mime = "image/gif"
            data = bytes
        case .webp(let bytes):
            mime = "image/webp"
            data = bytes
        case .avif(let bytes):
            mime = "image/avif"
            data = bytes
        }

        // ImageIO can reuse the cache policy of the first property request when creating
        // the frame. Allow reuse but defer the first decode until after both budget checks.
        let options =
            [
                kCGImageSourceShouldCache: true,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceShouldAllowFloat: false,
            ] as CFDictionary
        // Even a rejected container may require an ImageIO metadata scan.
        guard SVGExecution.spend(1 + data.count / 16), data.embeddedRasterMIMEType == mime,
            let source = CGImageSourceCreateWithData(data as CFData, options),
            let uti = CGImageSourceGetType(source) as String?, supports(uti),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
            var width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
            var height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0
        else { return nil }

        // A GIF's logical screen may be larger than the first frame.
        if case .gif = self {
            let screen = Array(data.dropFirst(6).prefix(4))
            guard screen.count == 4 else { return nil }
            width = max(width, Int(screen[0]) + (Int(screen[1]) << 8))
            height = max(height, Int(screen[2]) + (Int(screen[3]) << 8))
        }
        let depth = properties[kCGImagePropertyDepth] as? Int ?? 16
        return .init(source: source, options: options, width: width, height: height, depth: depth)
    }

    private func supports(_ uti: String) -> Bool {
        switch self {
        case .png: uti == "public.png"
        case .jpeg: uti == "public.jpeg"
        case .gif: uti == "com.compuserve.gif"
        case .webp: uti == "org.webmproject.webp" || uti == "public.webp"
        case .avif: uti == "public.avif"
        }
    }
}

private extension LayerTree.Image.Bitmap.Metadata {
    func decode() -> CGImage? {
        let pixels = width.multipliedReportingOverflow(by: height)
        guard SVGExecution.consume(.imagePixels, pixels.overflow ? -1 : pixels.partialValue), !pixels.overflow else {
            return nil
        }

        // Allow four components, 64-byte row alignment and 16-bit input. ImageIO is asked for
        // integer output. Account for the decoded first frame before asking for its pixels.
        guard (1...16).contains(depth) else { return nil }
        let bytesPerPixel = depth > 8 ? 8 : 4
        guard width <= (Int.max - 63) / bytesPerPixel else {
            _ = SVGExecution.consume(.imageBytes, -1)
            return nil
        }
        let rowBytes = (width * bytesPerPixel + 63) & ~63
        let estimate = rowBytes.multipliedReportingOverflow(by: height)
        guard SVGExecution.consume(.imageBytes, estimate.overflow ? -1 : estimate.partialValue), !estimate.overflow
        else {
            return nil
        }

        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options),
            image.width > 0, image.width <= width, image.height > 0, image.height <= height
        else { return nil }

        let actual = image.bytesPerRow.multipliedReportingOverflow(by: image.height)
        // A complete source status and a CGImage can both survive a damaged PNG data
        // stream. Request its pixels now, while failure can still reach the caller.
        guard !actual.overflow, actual.partialValue > 0,
            SVGExecution.consume(.imageBytes, max(0, actual.partialValue - estimate.partialValue)),
            let pixels = image.dataProvider?.data, CFDataGetLength(pixels) >= actual.partialValue
        else { return nil }
        return image
    }

}
#endif
