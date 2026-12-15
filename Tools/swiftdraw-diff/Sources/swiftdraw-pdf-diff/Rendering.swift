// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import CoreGraphics
import Foundation
import ImageIO
import SwiftDraw
import SwiftDrawDiffCore
import UniformTypeIdentifiers

/// One native drawing. Retain premultiplied components so colour and coverage can be
/// inspected independently, including nearly white shapes on transparent backgrounds.
struct Raster {
    static let maxDimension = 2400
    static let maxPixels = 4_194_304

    let size: PointSize
    let rgba: [UInt8]

    init(size: PointSize, draw: (CGContext) throws -> Void) throws {
        let width = size.width, height = size.height
        guard (1...Self.maxDimension).contains(width), (1...Self.maxDimension).contains(height),
            width * height <= Self.maxPixels
        else {
            throw Options.Error(
                "Output exceeds \(Self.maxDimension) pixels per edge or \(Self.maxPixels) pixels in total"
            )
        }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: Bitmap.sRGB,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { throw Options.Error("Cannot create a native bitmap") }
            context.interpolationQuality = .high
            try draw(context)
            context.flush()
        }
        self.size = size
        self.rgba = rgba
    }

    /// Diff counts non-white pixels. Invert the black composite so the background
    /// remains excluded from the denominator on both mattes.
    func composite(overBlack: Bool) -> Bitmap {
        var bitmap = Bitmap.white(width: size.width, height: size.height)
        for p in stride(from: 0, to: rgba.count, by: 4) {
            for c in p..<(p + 3) {
                bitmap.pixels[c] = overBlack ? 255 - rgba[c] : 255 - (rgba[p + 3] - min(rgba[p + 3], rgba[c]))
            }
        }
        return bitmap
    }

    var transparent: Bool {
        stride(from: 3, to: rgba.count, by: 4).allSatisfy { rgba[$0] == 0 }
    }

    func writePNG(to url: URL) throws {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
            let image = CGImage(
                width: size.width,
                height: size.height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: size.width * 4,
                space: Bitmap.sRGB,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            ),
            let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw Options.Error("Cannot create transparent PNG") }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw Options.Error("Cannot encode transparent PNG") }
    }
}

struct NativeDrawing {
    let svg: SVG
    let incomplete: Bool
    let pixels: PointSize
    let pageSize: CGSize

    let limits: SVG.Limits

    init(data: Data, scale: Int, viewport: PointSize? = nil, filterDownsampling: Int = 1) throws {
        guard filterDownsampling >= 1 else { throw Options.Error("Invalid filter downsampling factor") }
        var policy = SVG.Limits.untrusted
        policy.maxFilterDownsamplingFactor = filterDownsampling
        self.limits = policy
        let diagnostics = SVG.DiagnosticCounts()
        let svg: SVG
        do {
            svg = try SVG(parsing: data, limits: limits, diagnostics: diagnostics.record)
        } catch SVG.ParseError.unresolvedSize {
            svg = try SVG(
                parsing: data,
                defaultViewport: CGSize(width: 300, height: 150),
                limits: limits,
                diagnostics: diagnostics.record
            )
        }
        let w = svg.size.width, h = svg.size.height
        guard w.isFinite, h.isFinite, w > 0, h > 0, (1...3).contains(scale) else {
            throw Options.Error("Invalid SVG size or output scale")
        }
        self.svg = svg
        self.incomplete = diagnostics[.missingContent] > 0
        // Quartz may serialize a microscopic media box as zero. Change only the PDF page coordinates.
        let dimension = max(w, h)
        let factor = min(2048, max(32, 2 * dimension)) / dimension
        let page = CGSize(width: w * factor, height: h * factor)
        guard page.width.isFinite, page.height.isFinite, min(page.width, page.height) >= 0.000001 else {
            throw Options.Error("PDF page is too narrow to preserve its aspect ratio")
        }
        self.pageSize = page
        if let viewport {
            // A manifest's sampling rectangles require exactly these dimensions. Raster enforces the caps.
            let (width, height) = viewport.pixels(scale: scale)
            self.pixels = PointSize(width: width, height: height)
        } else {
            let aspect = min(w, h) / dimension
            let edge = min(
                dimension * CGFloat(scale),
                CGFloat(Raster.maxDimension),
                sqrt(CGFloat(Raster.maxPixels) / aspect)
            )
            // Rounding both sides independently can exceed the budget. Preserve the long edge in both orientations.
            let longer = max(1, Int(edge.rounded()))
            let shorter = min(Raster.maxPixels / longer, max(1, Int((edge * aspect).rounded())))
            let (width, height) = w >= h ? (longer, shorter) : (shorter, longer)
            self.pixels = PointSize(width: width, height: height)
        }
    }

    func direct() throws -> Raster {
        try Raster(size: pixels) { context in
            let baseCTM = context.ctm
            context.translateBy(x: 0, y: CGFloat(pixels.height))
            context.scaleBy(x: 1, y: -1)
            try context.draw(
                svg,
                in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height),
                baseCTM: baseCTM,
                limits: limits
            )
        }
    }

    func export() throws -> Data {
        try svg.pdfData(size: pageSize, limits: limits, maxBytes: 16 << 20)
    }

    func replay(_ data: Data) throws -> Raster {
        guard let provider = CGDataProvider(data: data as CFData),
            let document = CGPDFDocument(provider), document.numberOfPages == 1,
            let page = document.page(at: 1)
        else { throw Options.Error("PDF does not contain a single readable page") }
        let box = page.getBoxRect(.mediaBox)
        guard !box.isEmpty, box.origin == .zero,
            abs(box.width - pageSize.width) <= 0.01, abs(box.height - pageSize.height) <= 0.01
        else { throw Options.Error("PDF media box differs from the requested page") }
        return try Raster(size: pixels) { context in
            context.scaleBy(x: CGFloat(pixels.width) / box.width, y: CGFloat(pixels.height) / box.height)
            if svg.prefersCrispEdges { context.setShouldAntialias(false) }
            context.drawPDFPage(page)
        }
    }
}
