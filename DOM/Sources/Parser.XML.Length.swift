//
//  Parser.XML.Length.swift
//  SwiftDraw
//
//  Added by Misoservices for the Backdrop fork of SwiftDraw (altered source version).
//  Copyright 2026 Misoservices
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

import Foundation

// SVG 1.1 §7.10 "Units": geometry lengths in user units, resolved while parsing.
package extension XMLParser {

    /// Which side of the nearest viewport a percentage refers to (SVG 1.1 §7.10).
    enum LengthDirection {
        /// x, cx, x1, x2, rx, width
        case horizontal
        /// y, cy, y1, y2, ry, height
        case vertical
        /// r and other lengths: the viewport diagonal / √2
        case other
    }

    /// `<number>`, `<number><unit>` or `<number>%` in user units.
    /// Percentages resolve against the nearest viewport, `em` against the element's font-size
    /// and `ex` against the x-height, or half an em when that is unknown.
    /// Without a viewport (an element parsed on its own) a percentage stays its raw number.
    func resolveLength(_ value: String, _ direction: LengthDirection) throws -> DOM.Coordinate {
        let side = lengthContext.viewports.last?.reference(for: direction)
        guard let result = try resolvedDimension(value, percentageOf: side, standalone: true) else {
            throw Error.invalid
        }
        return result
    }

    /// SwiftDraw fork change. Parse root, nested SVG and shape lengths identically.
    /// A root dimension that needs an absent containing viewport stays unresolved
    /// so the viewBox and intrinsic aspect ratio can supply it.
    func resolvedDimension(
        _ value: String,
        percentageOf side: DOM.Float?,
        standalone: Bool = false
    ) throws -> DOM.Float? {
        if CSSMath.isUsed(in: value) {
            var isResolved = true
            let result = CSSMath.evaluate(value) { number, unit in
                let length = (try? resolvedDimension("1\(unit)", percentageOf: side, standalone: standalone)) ?? nil
                if length == nil, unit == "%" { isResolved = false }
                return length.map { number * Double($0) }
            }
            guard isResolved else { return nil }
            guard let result, DOM.Float(result).isFinite else { throw Error.invalid }
            return DOM.Float(result)
        }
        // SwiftDraw fork change. Whitespace may surround a dimension but must
        // not separate its numeric part from the unit or percent sign.
        var scanner = Scanner(text: value.trimmingCharacters(in: .whitespacesAndNewlines))
        scanner.scanner.charactersToBeSkipped = nil
        let number = try scanner.scanDouble()
        if scanner.isEOF { return DOM.Float(number) }
        let result: DOM.Float
        if scanner.scanStringIfPossible("%") {
            guard scanner.isEOF else { throw Error.invalid }
            guard let side else { return standalone ? DOM.Float(number) : nil }
            result = DOM.Float(number / 100) * side
        } else if let unit = scanner.scanUnit() {
            switch unit {
            case .em: result = DOM.Float(number) * lengthContext.font.size
            case .ex:
                guard scanner.isEOF,
                    let length = lengthContext.document.resolve(number, in: .ex, font: lengthContext.font)
                else { throw Error.invalid }
                result = length
            default: result = DOM.Float(number.apply(unit: unit))
            }
        } else if let unit = scanner.scanDocumentUnit(), scanner.isEOF {
            guard let length = lengthContext.document.resolve(number, in: unit, font: lengthContext.font) else {
                return nil
            }
            result = length
        } else {
            throw Error.invalid
        }
        guard scanner.isEOF, result.isFinite else { throw Error.invalid }
        return result
    }

    /// Gradients, pattern tiles and filter regions can inherit their units from
    /// a template. Keep percentages separate until the final viewport is known.
    func definitionCoordinate(
        _ attributes: any AttributeParser,
        _ key: String,
        percentages: inout Set<String>,
        initial: (source: XML.Element, value: DOM.Coordinate)? = nil
    ) throws -> DOM.Coordinate? {
        guard let raw = try attributes.parseString(key).map(CSSMath.simplify) else { return nil }
        // A sum of a percentage and a length has no single unit to keep.
        guard !CSSMath.isUsed(in: raw), let coordinate = try? resolvedDimension(raw, percentageOf: 1) else {
            guard let initial,
                attributes.options.contains(.skipInvalidElements) || attributes.options.contains(.skipInvalidAttributes)
            else { throw Error.invalidAttribute(name: key, value: raw) }
            warnGradient(initial.source, key, "Using the initial value for invalid gradient coordinate \(key).")
            percentages.insert(key)
            return initial.value
        }
        if raw.last(where: { !$0.isWhitespace }) == "%" { percentages.insert(key) }
        return coordinate
    }

    /// A nested viewport collects its definitions before the outer root does.
    /// Report each source attribute once, even if two gradients use the same ID.
    func warnGradient(_ source: XML.Element, _ key: String, _ message: @autoclosure () -> String) {
        guard let report = LogSink.diagnostics else { return }
        if lengthContext.viewports.count > 1 {
            let id = ObjectIdentifier(source)
            guard lengthContext.reportedCoordinates[id, default: []].insert(key).inserted else { return }
        }
        report(.warning(message()))
    }

    /// CSS declarations cascade in the same order as LayerTree. Each property
    /// is chosen independently before either font size or line height is computed.
    func fontMetrics(
        attributes: DOM.PresentationAttributes,
        style: (normal: DOM.PresentationAttributes, important: DOM.PresentationAttributes),
        matched: DOM.StyleSheet.Matched?,
        inheriting parent: DOM.FontMetrics
    ) -> DOM.FontMetrics {
        // Use the same invalid-at-computed-value resets as the final drawing.
        // Ordinary documents keep the fast path that reads only font fields.
        if !style.normal.resets.isEmpty || !style.important.resets.isEmpty
            || matched?.attributes.resets.isEmpty == false || matched?.importantAttributes.resets.isEmpty == false
        {
            var resolved = attributes
            if let matched { resolved = resolved.applyingAttributes(matched.attributes) }
            resolved = resolved.applyingAttributes(style.normal)
            if let matched { resolved = resolved.applyingAttributes(matched.importantAttributes) }
            return parent.applying(resolved.applyingAttributes(style.important), in: lengthContext.document)
        }
        // Resolve each declaration once. In particular a relative weight must not
        // be applied to an overridden weight from the same element.
        func winner<Value>(_ key: KeyPath<DOM.PresentationAttributes, Value?>) -> Value? {
            if let value = style.important[keyPath: key] { return value }
            if let value = matched?.importantAttributes[keyPath: key] { return value }
            if let value = style.normal[keyPath: key] { return value }
            if let value = matched?.attributes[keyPath: key] { return value }
            return attributes[keyPath: key]
        }
        return parent.applying(
            size: winner(\.fontSize),
            lineHeight: winner(\.lineHeight),
            family: winner(\.fontFamily),
            weight: winner(\.fontWeight),
            style: winner(\.fontStyle),
            writingMode: winner(\.writingMode),
            orientation: winner(\.textOrientation),
            whiteSpace: winner(\.whiteSpace),
            textTransform: winner(\.textTransform),
            in: lengthContext.document
        )
    }

    func parseLength(_ att: any AttributeParser, _ key: String, _ direction: LengthDirection) throws -> DOM.Coordinate {
        try att.parse(key) { try resolveLength($0, direction) }
    }

    func parseLength(_ att: any AttributeParser, _ key: String, _ direction: LengthDirection) throws -> DOM.Coordinate?
    {
        try att.parse(key, exp: { try resolveLength($0, direction) })
    }
}

extension XMLParser.Viewport {

    func reference(for direction: XMLParser.LengthDirection) -> DOM.Coordinate {
        switch direction {
        case .horizontal:
            return width
        case .vertical:
            return height
        case .other:
            return DOM.DocumentLengths.normalizedDiagonal(width, height)
        }
    }
}
