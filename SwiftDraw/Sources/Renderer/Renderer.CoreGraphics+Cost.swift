//
//  Renderer.CoreGraphics+Cost.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 31/8/25.
//  Copyright 2025 WhileLoop Pty Ltd. All rights reserved.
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
import CoreGraphics
import Foundation
import SwiftDrawDOM

// SwiftDraw fork change. Keep the original diagnostic cost for comparisons with
// earlier releases. File-cache admission uses the separate retained byte estimate.
extension SVG {
    /// Estimated bytes retained by this SVG's drawing commands and accessible text.
    ///
    /// Counts shared path, image and command storage once per document. Opaque framework
    /// allocations are approximated. Excludes source XML, the caller's destination,
    /// temporary filter and mask surfaces, and system-wide font and image caches.
    public var retainedByteCost: Int {
        var estimate = RetainedByteEstimate()
        estimate.add(MemoryLayout<Self>.stride)
        estimate.add(title?.utf8.count ?? 0)
        estimate.add(accessibilityLabel?.utf8.count ?? 0)
        estimate.add(accessibilityDescription?.utf8.count ?? 0)
        estimate.measure(commands)
        return estimate.bytes
    }
}

private struct RetainedByteEstimate {
    private(set) var bytes = 0
    private var objects = Set<ObjectIdentifier>()
    private var storage = Set<UInt>()

    mutating func add(_ size: Int, count: Int = 1) {
        let product = size.multipliedReportingOverflow(by: count)
        let sum = bytes.addingReportingOverflow(product.partialValue)
        bytes = product.overflow || sum.overflow ? .max : sum.partialValue
    }

    /// The immutable arrays are owned by the document for this traversal. Retain only
    /// the numeric identity of their backing stores, and never dereference a saved address.
    @discardableResult
    private mutating func charge<Element>(_ array: [Element]) -> Bool {
        guard !array.isEmpty else { return false }
        let id = array.withUnsafeBufferPointer { UInt(bitPattern: $0.baseAddress) }
        guard storage.insert(id).inserted else { return false }
        add(MemoryLayout<Element>.stride, count: array.capacity)
        return true
    }

    /// Descend once per command buffer. Comparing Core Graphics paths by value causes
    /// quadratic work on thousands of different placements of the same glyph.
    mutating func measure(_ root: [RendererCommand<CGTypes>]) {
        var pending = [root]
        while let commands = pending.popLast() {
            guard charge(commands) else { continue }
            for command in commands {
                switch command {
                case .clipToMask(let contents), .filterImage(_, let contents):
                    pending.append(contents)
                case .setFillPattern(let pattern):
                    pending.append(pattern.contents)
                case .pushFilterLayer(let filter):
                    measure(filter)
                case .setLineDash(_, let lengths):
                    charge(lengths)
                case .stroke(let path), .clipStrokeOutline(let path), .fill(let path, _), .setClip(let path, _):
                    if objects.insert(ObjectIdentifier(path)).inserted { add(path.estimatedCost) }
                case .draw(let image, _):
                    guard objects.insert(ObjectIdentifier(image)).inserted else { continue }
                    // Reserve at least RGBA8 even for indexed or opaque decoder output.
                    let row = image.width.multipliedReportingOverflow(by: 4)
                    add(row.overflow ? .max : max(row.partialValue, image.bytesPerRow), count: image.height)
                case .setFill(let color), .setStroke(let color):
                    if objects.insert(ObjectIdentifier(color)).inserted {
                        add(MemoryLayout<CGFloat>.stride, count: color.numberOfComponents)
                    }
                case .drawLinearGradient(let gradient, _, _), .drawRadialGradient(let gradient, _, _, _, _):
                    // Four components plus the location for each CGGradient stop. Only gradients
                    // with varying alpha retain the source stops for vector drawing as well.
                    if objects.insert(ObjectIdentifier(gradient.original)).inserted {
                        add(5 * MemoryLayout<CGFloat>.stride, count: gradient.stopCount)
                    }
                    if let source = gradient.translucent { charge(source.stops) }
                default:
                    break
                }
            }
        }
    }

    private mutating func measure(_ layer: LayerTree.FilterLayer) {
        guard charge(layer.primitives) else { return }
        for primitive in layer.primitives {
            charge(primitive.inputs)
            switch primitive.effect {
            case .colorMatrix(let values):
                charge(values)
            case .componentTransfer(let channels):
                for function in [channels.r, channels.g, channels.b, channels.a] {
                    switch function {
                    case .table(let values), .discrete(let values): charge(values)
                    default: break
                    }
                }
            case .convolveMatrix(let convolution):
                charge(convolution.kernelMatrix)
            case .image(let image):
                measure(image.layer)
            default:
                break
            }
        }
    }

    /// An feImage retains the layer used to generate its draw commands. Include paths
    /// and compressed bitmaps in addition to the decoded images in those commands.
    private mutating func measure(_ root: LayerTree.Layer) {
        var pending = [root]
        while let layer = pending.popLast() {
            guard objects.insert(ObjectIdentifier(layer)).inserted else { continue }
            if let mask = layer.mask { pending.append(mask) }
            pending.append(contentsOf: layer.filterImages.values)
            charge(layer.clip)
            charge(layer.transform)
            charge(layer.filters)
            guard charge(layer.contents) else { continue }
            for item in layer.contents {
                switch item {
                case .layer(let child):
                    pending.append(child)
                case .shape(let shape, _, _):
                    switch shape {
                    case .line(let points), .polygon(let points): charge(points)
                    case .path(let path): charge(path.segments)
                    default: break
                    }
                case .image(let image):
                    switch image.bitmap {
                    case .avif(let data), .gif(let data), .jpeg(let data), .png(let data), .webp(let data):
                        add(data.count)
                    }
                case .text(let string, _, _):
                    add(string.utf8.count)
                case .glyphs(let run):
                    charge(run.glyphs)
                    charge(run.positions)
                }
            }
        }
    }
}

extension [RendererCommand<CGTypes>] {

    var estimatedCost: Int {
        let commandCost = MemoryLayout<Self>.stride * count
        let pathCost = Set(allPaths).reduce(0) { $0 + $1.estimatedCost }
        let imageCost = Set(allImages).reduce(0) { $0 + $1.estimatedCost }
        return commandCost + pathCost + imageCost
    }
}

extension CGPath {

    var estimatedCost: Int {
        var total = 0
        applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint, .closeSubpath:
                total += MemoryLayout<CGPathElement>.stride + MemoryLayout<CGPoint>.stride
            case .addQuadCurveToPoint:
                total += MemoryLayout<CGPathElement>.stride + 2 * MemoryLayout<CGPoint>.stride
            case .addCurveToPoint:
                total += MemoryLayout<CGPathElement>.stride + 3 * MemoryLayout<CGPoint>.stride
            @unknown default:
                break
            }
        }
        return MemoryLayout<CGPath>.size + total
    }
}

extension CGImage {
    var estimatedCost: Int { bytesPerRow * height }
}

extension RendererCommand<CGTypes> {

    var allPaths: [CGPath] {
        switch self {
        case .setClip(path: let p, rule: _):
            return [p]
        case .setFillPattern(let p):
            return p.contents.allPaths
        case .clipToMask(let contents):
            return contents.allPaths
        case .stroke(let p):
            return [p]
        case .clipStrokeOutline(let p):
            return [p]
        case .fill(let p, rule: _):
            return [p]
        default:
            return []
        }
    }

    var allImages: [CGImage] {
        switch self {
        case .setFillPattern(let p):
            return p.contents.allImages
        case .clipToMask(let contents):
            return contents.allImages
        case .draw(image: let i, in: _):
            return [i]
        default:
            return []
        }
    }
}

extension [RendererCommand<CGTypes>] {

    var allPaths: [CGPath] {
        var paths = [CGPath]()
        for command in self {
            paths.append(contentsOf: command.allPaths)
        }
        return paths
    }

    var allImages: [CGImage] {
        var images = [CGImage]()
        for command in self {
            images.append(contentsOf: command.allImages)
        }
        return images
    }
}

#endif
