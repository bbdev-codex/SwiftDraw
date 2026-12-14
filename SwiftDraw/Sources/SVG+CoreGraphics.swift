//
//  SVG+CoreGraphics.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 24/5/17.
//  Copyright 2020 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

#if canImport(CoreGraphics)
public import CoreGraphics
public import Foundation

public extension CGContext {

    func draw(_ svg: SVG, in rect: CGRect? = nil) {
        draw(svg, in: rect, baseCTM: nil)
    }
}

extension CGContext {

    /// `baseCTM` is the context's default space (see `CGRenderer`); nil uses the current CTM.
    /// `filters` keeps filtered results between draws of the same SVG, e.g. by a view.
    func draw(_ svg: SVG, in rect: CGRect?, baseCTM: CGAffineTransform?, filters: CGFilterLayerDraw? = nil) {
        let defaultRect = CGRect(x: 0, y: 0, width: svg.size.width, height: svg.size.height)
        filters?.cache.prepare(for: svg, size: rect?.size ?? svg.size)
        let renderer = CGRenderer(context: self, baseCTM: baseCTM, filters: filters)
        saveGState()

        if let rect = rect, rect != defaultRect {
            translateBy(x: rect.origin.x, y: rect.origin.y)
            scaleBy(
                x: rect.width / svg.size.width,
                y: rect.height / svg.size.height
            )
        }
        renderer.perform(svg.commands)

        restoreGState()
    }
}

public extension CGContext {

    func draw(_ svg: SVG, in rect: CGRect, byTiling: Bool) {
        draw(svg, in: rect, byTiling: byTiling, tileScale: nil)
    }

    func draw(
        _ svg: SVG,
        in rect: CGRect,
        capInsets: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat),
        byTiling: Bool
    ) {
        draw(svg, in: rect, capInsets: capInsets, byTiling: byTiling, tileScale: nil)
    }
}

extension CGContext {

    /// `tileScale` is the device pixels per point to rasterize a tile at; nil reads it from the CTM.
    func draw(_ svg: SVG, in rect: CGRect, byTiling: Bool, tileScale: CGFloat?, filters: CGFilterLayerDraw? = nil) {
        guard byTiling else {
            draw(svg, in: rect, baseCTM: nil, filters: filters)
            return
        }
        filters?.cache.prepare(for: svg, size: rect.size)
        let size = svg.size
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
            rect.width > 0, rect.height > 0, rect.minX.isFinite, rect.minY.isFinite
        else { return }

        // whole tiles from rect's origin, the last row and column may overhang rect
        let grid = CGRect(
            origin: rect.origin,
            size: CGSize(
                width: ceil(rect.width / size.width) * size.width,
                height: ceil(rect.height / size.height) * size.height
            )
        )
        guard grid.width.isFinite, grid.height.isFinite else { return }
        saveGState()
        clip(to: grid)
        drawTiles(svg, from: CGRect(origin: .zero, size: size), in: grid, tileScale: tileScale, filters: filters)
        restoreGState()
    }

    func draw(
        _ svg: SVG,
        in rect: CGRect,
        capInsets: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat),
        byTiling: Bool,
        tileScale: CGFloat?,
        filters: CGFilterLayerDraw? = nil
    ) {
        guard capInsets != (0, 0, 0, 0) else {
            draw(svg, in: rect, byTiling: byTiling, tileScale: tileScale, filters: filters)
            return
        }
        filters?.cache.prepare(for: svg, size: rect.size)

        let source = Slice9(source: CGRect(origin: .zero, size: svg.size), capInsets: capInsets)
        let dest = Slice9(source: rect, capInsets: capInsets)

        draw(svg, from: source.topLeft, in: dest.topLeft, byTiling: false, tileScale: tileScale, filters: filters)
        draw(svg, from: source.topMid, in: dest.topMid, byTiling: byTiling, tileScale: tileScale, filters: filters)
        draw(svg, from: source.topRight, in: dest.topRight, byTiling: false, tileScale: tileScale, filters: filters)
        draw(svg, from: source.midLeft, in: dest.midLeft, byTiling: byTiling, tileScale: tileScale, filters: filters)
        draw(svg, from: source.center, in: dest.center, byTiling: byTiling, tileScale: tileScale, filters: filters)
        draw(svg, from: source.midRight, in: dest.midRight, byTiling: byTiling, tileScale: tileScale, filters: filters)
        draw(svg, from: source.bottomLeft, in: dest.bottomLeft, byTiling: false, tileScale: tileScale, filters: filters)
        draw(
            svg,
            from: source.bottomMid,
            in: dest.bottomMid,
            byTiling: byTiling,
            tileScale: tileScale,
            filters: filters
        )
        draw(
            svg,
            from: source.bottomRight,
            in: dest.bottomRight,
            byTiling: false,
            tileScale: tileScale,
            filters: filters
        )
    }

    private func draw(
        _ svg: SVG,
        from source: CGRect,
        in rect: CGRect,
        byTiling: Bool,
        tileScale: CGFloat?,
        filters: CGFilterLayerDraw?
    ) {
        saveGState()
        clip(to: [rect])
        if byTiling {
            drawTiles(svg, from: source, in: rect, tileScale: tileScale, filters: filters)
        } else {
            drawStretched(svg, from: source, in: rect, filters: filters)
        }
        restoreGState()
    }

    // draws source of svg at its own size, repeated from rect's origin across the clip.
    // Rendering the SVG (filters included) once per tile can take seconds for a small SVG tiled across
    // a window, so a single tile is rasterized at device scale and CoreGraphics repeats the image.
    // PDF keeps vector tiles; any tile count of 1 or less renders directly.
    private func drawTiles(
        _ svg: SVG,
        from source: CGRect,
        in rect: CGRect,
        tileScale: CGFloat?,
        filters: CGFilterLayerDraw?
    ) {
        guard source.width > 0, source.height > 0 else { return }
        let visible = rect.intersection(boundingBoxOfClipPath)
        guard !visible.isNull, !visible.isEmpty else { return }
        guard let grid = Self.tileGrid(of: source.size, in: rect, visible: visible) else { return }
        if grid.columns.count > 1 || grid.rows.count > 1, !isPDFContext,
            let image = makeTileImage(svg, from: source, scale: tileScale ?? deviceScale, filters: filters)
        {
            draw(image, in: CGRect(origin: rect.origin, size: source.size), byTiling: true)
            return
        }
        // A vector destination repeats the entire command stream per tile.
        let budget = SVG.Limits.default.maxWork / max(1, svg.commands.count)
        guard grid.columns.count <= budget / grid.rows.count else { return }
        for tile in Self.tiles(of: source.size, in: rect, visible: visible) {
            guard !Task.isCancelled else { return }
            saveGState()
            clip(to: tile)
            drawStretched(svg, from: source, in: tile, filters: filters)
            restoreGState()
        }
    }

    private func drawStretched(_ svg: SVG, from source: CGRect, in rect: CGRect, filters: CGFilterLayerDraw?) {
        translateBy(x: rect.origin.x, y: rect.origin.y)
        scaleBy(
            x: rect.width / source.width,
            y: rect.height / source.height
        )
        translateBy(x: -source.minX, y: -source.minY)
        CGRenderer(context: self, filters: filters).perform(svg.commands)
    }

    // source of svg rasterized at scale pixels per point. Drawn with draw(_:in:) the image lands
    // exactly where the vector drawing would, whichever way the context is flipped.
    func makeTileImage(_ svg: SVG, from source: CGRect, scale: CGFloat, filters: CGFilterLayerDraw? = nil) -> CGImage? {
        guard SVG.canRasterize(size: source.size, scale: scale),
            let width = Int(exactly: ceil(source.width * scale)),
            let height = Int(exactly: ceil(source.height * scale)),
            width <= Self.maxTilePixels / height,
            let bitmap = CGContext.makeFilterLayer(
                width: width,
                height: height,
                colorSpace: isBitmapContext ? colorSpace : nil
            )
        else {
            return nil
        }
        bitmap.scaleBy(x: CGFloat(width) / source.width, y: CGFloat(height) / source.height)
        bitmap.translateBy(x: -source.minX, y: -source.minY)
        CGRenderer(context: bitmap, filters: filters).perform(svg.commands)
        return bitmap.makeImage()
    }

    static let maxTilePixels = 4096 * 4096

    // device pixels per point along the larger axis, at least 1
    var deviceScale: CGFloat {
        let t = userSpaceToDeviceSpaceTransform
        return max(1, hypot(t.a, t.b), hypot(t.c, t.d))
    }

    var isPDFContext: Bool {
        (CFCopyDescription(self) as String).contains("(kCGContextTypePDF)")
    }

    // tiles of size laid out from rect's origin, limited to those intersecting visible
    static func tiles(of size: CGSize, in rect: CGRect, visible: CGRect) -> [CGRect] {
        guard let grid = tileGrid(of: size, in: rect, visible: visible),
            grid.columns.count <= 262_144 / grid.rows.count
        else { return [] }
        var tiles = [CGRect]()
        tiles.reserveCapacity(grid.columns.count * grid.rows.count)
        for r in grid.rows {
            for c in grid.columns {
                tiles.append(
                    CGRect(
                        x: rect.minX + CGFloat(c) * size.width,
                        y: rect.minY + CGFloat(r) * size.height,
                        width: size.width,
                        height: size.height
                    )
                )
            }
        }
        return tiles
    }

    // SwiftDraw fork change. Determine the repeat count before allocating any tile array.
    private static func tileGrid(
        of size: CGSize,
        in rect: CGRect,
        visible: CGRect
    ) -> (columns: Range<Int>, rows: Range<Int>)? {
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
            let cols = Int(exactly: ceil(rect.width / size.width)),
            let rows = Int(exactly: ceil(rect.height / size.height)),
            let left = Int(exactly: floor((visible.minX - rect.minX) / size.width)),
            let right = Int(exactly: ceil((visible.maxX - rect.minX) / size.width)),
            let top = Int(exactly: floor((visible.minY - rect.minY) / size.height)),
            let bottom = Int(exactly: ceil((visible.maxY - rect.minY) / size.height))
        else { return nil }
        let c0 = max(0, left), c1 = min(cols, right)
        let r0 = max(0, top), r1 = min(rows, bottom)
        guard c0 < c1, r0 < r1,
            c1 - c0 <= SVG.Limits.default.maxWork / (r1 - r0)
        else { return nil }
        return (c0..<c1, r0..<r1)
    }
}

public extension SVG {

    func pdfData() throws -> Data {
        let (bounds, pixelsWide, pixelsHigh) = Self.makeBounds(size: size, scale: 1)
        guard pixelsWide > 0, pixelsHigh > 0 else { throw Error("Invalid PDF page size") }
        var mediaBox = CGRect(x: 0.0, y: 0.0, width: CGFloat(pixelsWide), height: CGFloat(pixelsHigh))

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else {
            throw Error("Failed to create CGContext")
        }

        ctx.beginPage(mediaBox: &mediaBox)
        // SwiftDraw fork change. Pattern matrices must include the SVG-to-PDF flip.
        let baseCTM = ctx.ctm
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: mediaBox.size.height)
        ctx.concatenate(flip)
        ctx.draw(self, in: bounds, baseCTM: baseCTM)
        ctx.endPage()
        ctx.closePDF()

        return data as Data
    }

    private struct Error: LocalizedError {
        var errorDescription: String?

        init(_ message: String) {
            self.errorDescription = message
        }
    }
}

extension SVG {

    static func makeBounds(size: CGSize, scale: CGFloat) -> (bounds: CGRect, pixelsWide: Int, pixelsHigh: Int) {
        guard size.width > 0, size.height > 0, scale > 0,
            let width = Int(exactly: ceil(size.width * scale)), width > 0,
            let height = Int(exactly: ceil(size.height * scale)), height > 0
        else { return (.zero, 0, 0) }
        let bounds = CGRect(
            x: 0,
            y: 0,
            width: size.width * scale,
            height: size.height * scale
        )

        return (bounds, width, height)
    }

    // SwiftDraw fork change. A narrow image may fit the area budget and still exceed safe row
    // dimensions. Validate both axes at the final backing scale before entering a system allocator.
    static func canRasterize(size: CGSize, scale: CGFloat) -> Bool {
        guard size.width > 0, size.height > 0, scale > 0, scale.isFinite else { return false }
        let width = ceil(size.width * scale)
        let height = ceil(size.height * scale)
        #if os(watchOS)
        let maxPixels = 4 * 1024 * 1024
        #elseif os(macOS)
        let maxPixels = 64 * 1024 * 1024
        #else
        let maxPixels = 24 * 1024 * 1024
        #endif
        return width >= 1 && height >= 1 && width <= 32768 && height <= 32768
            && width * height <= CGFloat(maxPixels)
    }
}

private extension SVG.Insets {
    func applying(sx: CGFloat, sy: CGFloat) -> Self {
        Self(
            top: top * sy,
            left: left * sx,
            bottom: bottom * sy,
            right: right * sx
        )
    }
}

private extension LayerTree.Size {
    init(_ size: CGSize) {
        self.width = LayerTree.Float(size.width)
        self.height = LayerTree.Float(size.height)
    }
}

struct Slice9 {
    var source: CGRect
    var capInsets: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat)

    var topLeft: CGRect {
        CGRect(x: source.minX, y: source.minY, width: capInsets.left, height: capInsets.top)
    }

    var bottomLeft: CGRect {
        CGRect(x: source.minX, y: source.height - capInsets.bottom, width: capInsets.left, height: capInsets.bottom)
    }

    var topRight: CGRect {
        CGRect(x: source.maxX - capInsets.right, y: source.minY, width: capInsets.right, height: capInsets.top)
    }

    var bottomRight: CGRect {
        CGRect(
            x: source.maxX - capInsets.right,
            y: source.maxY - capInsets.bottom,
            width: capInsets.right,
            height: capInsets.bottom
        )
    }

    var midLeft: CGRect {
        CGRect(
            x: source.minX,
            y: capInsets.top,
            width: capInsets.left,
            height: source.maxY - capInsets.top - capInsets.bottom
        )
    }

    var midRight: CGRect {
        CGRect(
            x: source.maxX - capInsets.right,
            y: capInsets.top,
            width: capInsets.right,
            height: source.maxY - capInsets.top - capInsets.bottom
        )
    }

    var topMid: CGRect {
        CGRect(
            x: capInsets.left,
            y: source.minY,
            width: source.maxX - capInsets.left - capInsets.right,
            height: capInsets.top
        )
    }

    var bottomMid: CGRect {
        CGRect(
            x: capInsets.left,
            y: source.maxY - capInsets.bottom,
            width: source.maxX - capInsets.left - capInsets.right,
            height: capInsets.bottom
        )
    }

    var center: CGRect {
        CGRect(
            x: capInsets.left,
            y: capInsets.top,
            width: source.maxX - capInsets.left - capInsets.right,
            height: source.maxY - capInsets.top - capInsets.bottom
        )
    }
}

#endif
