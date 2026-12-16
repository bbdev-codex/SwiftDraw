//
//  LayerTree.Builder.DocumentFonts.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 4/6/17.
//  Copyright 2020 WhileLoop Pty Ltd. All rights reserved.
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

// SwiftDraw fork change. Resolve local faces and private font data within
// the owning document. No installed-font registration or global CSS aliases.

import Foundation
import SwiftDrawDOM
import SwiftDrawWOFF
#if !canImport(Darwin)
import Synchronization
#endif
#if canImport(CoreText) && canImport(CoreGraphics)
import CoreText
import CoreGraphics
#endif

extension LayerTree.Builder {
    final class DocumentFonts: SVGFontMeasurements {
        typealias Font = LayerTree.TextAttributes.Font
        private struct Choice { let font: Font? }
        private let choices = Mutex([Int: Choice]())
        private let fontFaces: FontFaceIndex
        var hasSubsets: Bool { fontFaces.hasSubsets }
        private let embeddedFonts = Mutex([DOM.FontFace.Source: Result<Font, any Swift.Error>]())

        init(styles: [DOM.StyleSheet]) {
            fontFaces = FontFaceIndex(styles)
        }

        #if canImport(CoreText) && canImport(CoreGraphics)
        // A name must keep its exact UTF-8 spelling. Swift String equality
        // would merge canonically equivalent CSS family names.
        struct Key: Hashable {
            enum Family: Hashable {
                case name(Data)
                case keyword(DOM.FontFamily.Keyword)
            }
            let families: [Family]
            let size: DOM.Float
            let weight: Int
            let style: DOM.FontStyle

            init(_ metrics: DOM.FontMetrics) {
                families = metrics.family.map {
                    switch $0 {
                    case .name(let name): .name(Data(name.utf8))
                    case .keyword(let keyword): .keyword(keyword)
                    }
                }
                size = metrics.size
                weight = metrics.weight
                style = metrics.style
            }
        }

        private struct MeasureKey: Hashable {
            let font: Key
            let property: DOM.FontMeasurement
        }

        // Cache a missing glyph as well as a measured length. Never repeat
        // an entire family search on every use of the CSS fallback.
        private struct Measurement {
            let length: DOM.Float?
        }

        private struct Measurements {
            private var values = [MeasureKey: Measurement]()
            private var keys = [MeasureKey]()
            private var next = 0

            subscript(key: MeasureKey) -> Measurement? { values[key] }

            // Rotate through one fixed-size window shared by all metrics.
            mutating func insert(_ value: Measurement, for key: MeasureKey) {
                guard values.updateValue(value, forKey: key) == nil else { return }
                if keys.count < 256 {
                    keys.append(key)
                } else {
                    values.removeValue(forKey: keys[next])
                    keys[next] = key
                    next = (next + 1) % keys.count
                }
            }
        }

        private let measurements = Mutex(Measurements())
        #endif

        func measure(_ property: DOM.FontMeasurement, for metrics: DOM.FontMetrics) -> DOM.Float? {
            #if canImport(CoreText) && canImport(CoreGraphics)
            guard metrics.size > 0, metrics.size <= 4096, metrics.family.count <= 64,
                LayerTree.Builder.admitFamilies(metrics.family), SVGResourceBudget.spend(8)
            else { return nil }
            var bytes = 0
            for case .name(let name) in metrics.family {
                bytes += name.utf8.count
                guard bytes <= 8192 else { return nil }
            }
            let key = MeasureKey(font: Key(metrics), property: property)
            if let cached = measurements.withLock({ $0[key] }) { return cached.length }
            // Font matching, decoding and platform lookups happen outside
            // the lock, using the requested size even for a fractional em.
            let length = lookup(property, for: metrics).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            guard SVGResourceBudget.spend(0) else { return nil }
            measurements.withLock { $0.insert(Measurement(length: length), for: key) }
            return length
            #else
            return nil
            #endif
        }

        #if canImport(CoreText) && canImport(CoreGraphics)
        private func lookup(_ property: DOM.FontMeasurement, for metrics: DOM.FontMetrics) -> DOM.Float? {
            let character: Unicode.Scalar?
            switch property {
            case .advance(let scalar, _): character = scalar
            case .lineHeight, .xHeight, .capHeight: character = nil
            }
            guard
                let (face, primary, glyph) = firstFace(
                    in: metrics.family,
                    weight: metrics.weight,
                    style: metrics.style,
                    size: CGFloat(metrics.size),
                    lookupCost: 512,
                    character: character
                )
            else { return nil }
            switch property {
            case .lineHeight:
                let ascent = LayerTree.Builder.browserAscent(of: face, primary: primary)
                return LayerTree.Builder.normalLineHeight(ascent: ascent, face: face)
            case .xHeight:
                return Self.xHeight(of: face)
            case .capHeight:
                let height = CTFontGetCapHeight(face)
                return DOM.Float(height.isFinite && height > 0 ? height : CTFontGetAscent(face))
            case .advance(_, let vertical):
                guard var glyph else { return nil }
                let orientation: CTFontOrientation = vertical ? .vertical : .horizontal
                // Use the metric of the selected face. Synthetic bold paints
                // an extra copy of the glyph but does not change a CSS unit.
                return DOM.Float(CTFontGetAdvancesForGlyphs(face, orientation, &glyph, nil, 1))
            }
        }

        /// Apple's x-height metric and the drawn top of x can differ,
        /// particularly in a mixed-script family. When the glyph exists
        /// prefer its extent above the baseline, as in browser layout.
        private static func xHeight(of face: CTFont) -> DOM.Float? {
            var code: UniChar = 0x0078
            var glyph = CGGlyph()
            if CTFontGetGlyphsForCharacters(face, &code, &glyph, 1), glyph != 0 {
                let box = CTFontGetBoundingRectsForGlyphs(face, .horizontal, &glyph, nil, 1)
                if !box.isEmpty, box.maxY.isFinite, box.maxY > 0 { return DOM.Float(box.maxY) }
            }
            let height = CTFontGetXHeight(face)
            return height.isFinite && height > 0 ? DOM.Float(height) : nil
        }

        /// First available face for line and table metrics, or first
        /// face with an actual glyph for a character-relative length.
        /// Stop before decoding any unused fallback data.
        func firstFace(
            in families: [DOM.FontFamily],
            weight: Int,
            style: DOM.FontStyle,
            size: CGFloat,
            lookupCost: Int,
            character: Unicode.Scalar? = nil
        ) -> (CTFont, Font, CGGlyph?)? {
            func resolve(_ candidate: Font) -> (CTFont, Font, CGGlyph?)? {
                guard SVGResourceBudget.spend(lookupCost),
                    let face = CGProvider.fontForMetrics(
                        for: candidate,
                        weight: weight,
                        isItalic: style != .normal,
                        size: size
                    )
                else { return nil }
                guard let character else { return (face, candidate, nil) }
                // Both CSS probes are single BMP scalars (U+0030 and U+6C34).
                var glyph = CGGlyph()
                guard var code = UniChar(exactly: character.value),
                    CTFontGetGlyphsForCharacters(face, &code, &glyph, 1), glyph != 0
                else { return nil }
                return (face, candidate, glyph)
            }
            for family in families {
                guard SVGResourceBudget.spend(64) else { return nil }
                var result: (CTFont, Font, CGGlyph?)?
                visitFonts(in: family, weight: weight, style: style, request: .metric(character ?? " ")) { candidate in
                    result = resolve(candidate)
                    return result == nil
                }
                if let result { return result }
            }
            return resolve(.name("Times"))
        }
        #endif
    }
}

extension LayerTree.Builder.DocumentFonts {
    func makeFonts(
        with family: DOM.FontFamily,
        weight: Int = 400,
        style: DOM.FontStyle = .normal,
        usage: LayerTree.Builder.FontUsage? = nil
    ) -> [Font] {
        var fonts: [Font] = []
        visitFonts(in: family, weight: weight, style: style, request: .document(usage)) { candidate in
            fonts.append(candidate)
            return true
        }
        return SVGResourceBudget.spend(0) ? fonts : []
    }

    private enum Request {
        case document(LayerTree.Builder.FontUsage?)
        case metric(Unicode.Scalar)

        var documentOrder: Bool {
            if case .document = self { return true }
            return false
        }

        func includes(_ coverage: LayerTree.FontCoverage) -> Bool {
            switch self {
            case .document(let usage): usage?.needs(coverage) ?? true
            case .metric(let scalar): coverage.range.contains(scalar)
            }
        }
    }

    /// Resolve one family at a time. Keep looking only while the visitor
    /// needs another candidate. A tie among CSS rules gives later rules
    /// priority when looking up the first available font (CSS Fonts 4 §5.2).
    private func visitFonts(
        in family: DOM.FontFamily,
        weight: Int,
        style: DOM.FontStyle,
        request: Request,
        while visit: (Font) -> Bool
    ) {
        let fallback: Font
        switch family {
        case .keyword(.serif): fallback = .name("Times")
        case .keyword(.sansSerif): fallback = .name("Helvetica")
        case .keyword(.systemUI): fallback = .systemUI
        case .keyword(.monospace): fallback = .name("Courier")
        case .keyword(.fantasy): fallback = .name("Papyrus")
        case .keyword(.cursive): fallback = .name("Apple Chancery")
        case .name(let name):
            let candidates = fontFaces.faces(for: name)
            if !candidates.isEmpty {
                guard SVGResourceBudget.spend(128 * candidates.count) else { return }
                let matches = LayerTree.Builder.matchFontFaces(candidates, weight: weight, style: style, by: \.face)
                var available = false
                for index in matches.indices {
                    let entry = matches[request.documentOrder ? index : matches.count - index - 1]
                    guard SVGResourceBudget.spend(128) else { return }
                    // CSS Fonts 4 §5.2. Line metrics require space in the declared range
                    // but no actual glyph. Character metrics require both range and glyph.
                    // A masked alias still hides the installed family of the same name.
                    if let coverage = entry.coverage, !request.includes(coverage) {
                        available = true
                        continue
                    }
                    guard let font = sourceFont(for: entry) else { continue }
                    available = true
                    let synthesis = LayerTree.Builder.makeFontSynthesis(for: entry.face, weight: weight, style: style)
                    let styled = synthesis.isEmpty ? font : .synthesized(font, synthesis)
                    if request.documentOrder, let coverage = entry.coverage {
                        guard visit(.restricted(styled, coverage)) else { return }
                    } else if !visit(styled) {
                        return
                    }
                }
                if available || !SVGResourceBudget.spend(0) { return }
            }
            fallback = .name(name)
        }
        _ = visit(fallback)
    }

    /// A declaration can have many sources. Remember both successful and
    /// failed lookups by a small document-local index. Huge data URLs and
    /// hint strings never have to be rehashed for each styled run.
    private func sourceFont(for entry: LayerTree.Builder.FontFaceIndex.Entry) -> Font? {
        if let hit = choices.withLock({ $0[entry.index] }) { return hit.font }
        var result: Font?
        for (index, source) in entry.face.src.enumerated() {
            if index != 0, !SVGResourceBudget.spend(128) { return nil }
            if let font = try? makeFont(for: source) {
                result = font
                break
            }
        }
        guard SVGResourceBudget.spend(0) else { return nil }
        choices.withLock { $0[entry.index] = Choice(font: result) }
        return result
    }

    func makeFont(for source: DOM.FontFace.Source) throws -> LayerTree.TextAttributes.Font {
        switch source {
        case .local(let name):
            try SVGResourceBudget.charge(.work, name.utf8.count)
            // CSS Fonts 4 §4.3.2: an installed face by full name or PostScript name; when it is not
            // installed this source fails and the next one in `src` is tried
            #if canImport(CoreText)
            guard let postScriptName = CGProvider.installedFontPostScriptName(name) else {
                throw LayerTree.Error.invalid("font not installed: \(name)")
            }
            return .postScript(postScriptName)
            #else
            return .postScript(name)
            #endif
        case let .url(url: url, format: format):
            // SwiftDraw fork change. Data fonts are private to this document. Keep successes and failures
            // so a long text with many runs never repeatedly decodes the same source.
            try SVGResourceBudget.charge(.work, (format?.utf8.count ?? 0) + url.absoluteString.utf8.count / 16)
            if let cached = embeddedFonts.withLock({ $0[source] }) { return try cached.get() }
            let result = Result { try Self.decodeEmbeddedFont(url: url, format: format) }
            embeddedFonts.withLock { $0[source] = result }
            return try result.get()
        }
    }

    private static func decodeEmbeddedFont(url: URL, format: String?) throws -> LayerTree.TextAttributes.Font {
        guard let (mime, data) = url.decodedData else {
            throw LayerTree.Error.invalid("unavailable embedded font")
        }
        func reserve(_ bytes: Int) throws {
            try SVGResourceBudget.charge(.fontBytes, bytes)
        }

        // Always process compressed headers here. A mislabeled font must not reach the platform's
        // font reader as a nominally small uncompressed sfnt file.
        let format = format?.lowercased()
        if data.starts(with: "wOFF".utf8) || mime == "font/woff" || format == "woff" {
            #if canImport(Compression)
            return try .truetype(WOFFDecoder.decodeWOFF(data, reservingBytes: reserve))
            #else
            throw LayerTree.Error.invalid("unsupported WOFF font")
            #endif
        }
        if data.starts(with: "wOF2".utf8) || mime == "font/woff2" || format == "woff2" {
            #if canImport(Compression)
            return try .truetype(WOFFDecoder.decodeWOFF2(data, reservingBytes: reserve))
            #else
            throw LayerTree.Error.invalid("unsupported WOFF2 font")
            #endif
        }
        guard
            ["font/truetype", "font/ttf", "font/opentype", "font/otf"].contains(mime)
                || format == "truetype" || format == "opentype"
        else { throw LayerTree.Error.invalid("unsupported embedded font") }
        try reserve(data.count)
        return .truetype(data)
    }
}
