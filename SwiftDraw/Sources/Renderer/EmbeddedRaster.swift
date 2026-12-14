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
        let data: Data
        switch self {
        case .png(let bytes):
            guard bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { return nil }
            data = bytes
        case .jpeg(let bytes):
            guard bytes.starts(with: [0xFF, 0xD8, 0xFF]) else { return nil }
            data = bytes
        case .webp(let bytes):
            guard bytes.starts(with: "RIFF".utf8), bytes.dropFirst(8).starts(with: "WEBP".utf8) else { return nil }
            data = bytes
        case .avif(let bytes):
            guard bytes.dropFirst(4).starts(with: "ftyp".utf8) else { return nil }
            data = bytes
        }

        let metadataOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard SVGExecution.spend(),
            let source = CGImageSourceCreateWithData(data as CFData, metadataOptions),
            let uti = CGImageSourceGetType(source) as String?, supports(uti),
            CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, metadataOptions) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0
        else { return nil }

        let pixels = width.multipliedReportingOverflow(by: height)
        guard SVGExecution.consume(.imagePixels, pixels.overflow ? -1 : pixels.partialValue), !pixels.overflow else {
            return nil
        }

        // Allow four components, 64-byte row alignment and 16-bit input. ImageIO is asked for
        // integer output. Account for the decoded first frame before asking for its pixels.
        let depth = properties[kCGImagePropertyDepth] as? Int ?? 16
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

        let options =
            [
                kCGImageSourceShouldCache: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceShouldAllowFloat: false,
            ] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options),
            image.width == width, image.height == height
        else { return nil }

        let actual = image.bytesPerRow.multipliedReportingOverflow(by: image.height)
        guard !actual.overflow,
            SVGExecution.consume(.imageBytes, max(0, actual.partialValue - estimate.partialValue))
        else { return nil }
        return image
    }

    private func supports(_ uti: String) -> Bool {
        switch self {
        case .png: uti == "public.png"
        case .jpeg: uti == "public.jpeg"
        case .webp: uti == "org.webmproject.webp" || uti == "public.webp"
        case .avif: uti == "public.avif"
        }
    }
}
#endif
