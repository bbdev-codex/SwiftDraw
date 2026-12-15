// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension LayerTree.Builder {
    /// A context measurement and the first placement share the child document.
    /// Each additional placement still pays its own parsing and expansion costs.
    final class ImageMeasurements {
        var sizes = [ObjectIdentifier: LayerTree.Size?]()
        private var pending = [ObjectIdentifier: DOM.SVG]()

        func measureSVG(_ data: Data, in image: DOM.Image) throws -> LayerTree.Size {
            let child = try parse(data, in: image)
            pending[ObjectIdentifier(image)] = child
            return LayerTree.Size(child.width, child.height)
        }

        func takeDocument(_ data: Data, in image: DOM.Image) throws -> DOM.SVG {
            let id = ObjectIdentifier(image)
            if let measured = pending.removeValue(forKey: id) { return measured }
            let child = try parse(data, in: image)
            if image.width == nil || image.height == nil {
                sizes[id] = LayerTree.Size(child.width, child.height)
            }
            return child
        }

        private func parse(_ data: Data, in image: DOM.Image) throws -> DOM.SVG {
            let element = try XML.SAXParser.parse(data: data)
            // A viewBox supplies its own intrinsic ratio even with percentage root lengths.
            // Without one the image frame supplies the containing viewport for percentages.
            let viewport = SwiftDrawDOM.XMLParser.Viewport(width: image.width ?? 300, height: image.height ?? 150)
            let parser = SwiftDrawDOM.XMLParser(
                options: .skipInvalidElements,
                defaultViewport: element.attributes["viewBox"] == nil ? viewport : nil
            )
            return try parser.parseSVG(element)
        }
    }

    /// SVG 2 §12.3. The image and the referenced root have separate clipping rectangles.
    /// A fresh parser and builder isolate CSS, IDs and fonts. The operation's resource budget,
    /// cancellation and diagnostics continue across each embedded document boundary.
    static func makeEmbeddedSVG(
        _ data: Data,
        in image: DOM.Image,
        languages: [String],
        depth: Int,
        filtersEnabled: Bool,
        overflow: DOM.Overflow,
        measurements: ImageMeasurements?
    ) throws -> LayerTree.Layer {
        guard SVGResourceBudget.allows(.referenceDepth, depth), depth <= maxReferenceDepth,
            SVGResourceBudget.consume(.references, 1), SVGResourceBudget.consume(.layers, 2)
        else {
            try SVGResourceBudget.check()
            throw LayerTree.Error.invalid("Embedded SVG is too deep")
        }

        let child = try (measurements ?? ImageMeasurements()).takeDocument(data, in: image)

        let w = child.width
        let h = child.height
        guard w > 0, h > 0 else { throw LayerTree.Error.invalid("Empty SVG image") }
        let width = image.width ?? ((image.height ?? h) * w / h)
        let height = image.height ?? ((image.width ?? w) * h / w)
        let x = image.x ?? 0
        let y = image.y ?? 0
        let aspect = image.preserveAspectRatio ?? .default
        let fit = aspect.fit(contentWidth: w, contentHeight: h, viewportWidth: width, viewportHeight: height)
        guard
            [width, height, x, y, x + fit.tx, y + fit.ty, fit.sx, fit.sy, w * fit.sx, h * fit.sy].allSatisfy(
                \.isFinite
            ),
            width > 0, height > 0, fit.sx > 0, fit.sy > 0
        else { throw LayerTree.Error.invalid("Invalid SVG image dimensions") }

        // The outer image determines the aspect fit. Map the root's viewBox to its intrinsic
        // rectangle without applying a second meet/slice alignment inside that rectangle.
        child.x = nil
        child.y = nil
        child.preserveAspectRatio = .init(align: .none)
        let builder = Self(svg: child, languages: languages, ancestorDepth: depth, filtersEnabled: filtersEnabled)
        let root = builder.makeDocumentLayer()
        let placement = LayerTree.Layer()
        // SVG 2 §3. The image is an independent document. Only the outer image
        // element can blend the result with its surroundings. Normal painting
        // produces the same result without an additional transparency group.
        placement.isolated = builder.hasBlends
        placement.transform = [.translate(tx: x + fit.tx, ty: y + fit.ty), .scale(sx: fit.sx, sy: fit.sy)]
        let childOverflow = DOM.presentationAttributes(for: child, styles: child.styles).overflow ?? .hidden
        if childOverflow == .hidden || childOverflow == .scroll {
            let bounds = LayerTree.Rect(x: 0, y: 0, width: w, height: h)
            placement.clip = [.init(shape: .rect(within: bounds, radii: .zero), transform: .identity)]
        }
        placement.appendContents(.layer(root))

        guard overflow == .hidden || overflow == .scroll else { return placement }
        let frame = LayerTree.Layer()
        let bounds = LayerTree.Rect(x: x, y: y, width: width, height: height)
        frame.clip = [.init(shape: .rect(within: bounds, radii: .zero), transform: .identity)]
        frame.appendContents(.layer(placement))
        return frame
    }
}
