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
        private let fontFaces: FontFaceIndex
        private let embeddedFonts = Mutex([DOM.FontFace.Source: Result<Font, any Swift.Error>]())

        init(styles: [DOM.StyleSheet]) {
            fontFaces = FontFaceIndex(styles)
        }

        #if canImport(CoreText) && canImport(CoreGraphics)
        // A name must keep its exact UTF-8 spelling. Swift String equality
        // would merge canonically equivalent CSS family names.
        private struct Key: Hashable {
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

        private let heights = Mutex([Key: DOM.Float]())
        #endif

        func normalLineHeight(for metrics: DOM.FontMetrics) -> DOM.Float? {
            #if canImport(CoreText) && canImport(CoreGraphics)
            guard metrics.size > 0, metrics.size <= 4096, metrics.family.count <= 64,
                LayerTree.Builder.admitFamilies(metrics.family), SVGResourceBudget.spend(8)
            else { return nil }
            var bytes = 0
            for case .name(let name) in metrics.family {
                bytes += name.utf8.count
                guard bytes <= 8192 else { return nil }
            }
            let key = Key(metrics)
            if let cached = heights.withLock({ $0[key] }) { return cached }
            // Font matching, decoding and the platform lookup all run outside
            // the cache lock. Never measure a multiplied 1-point font.
            guard let height = measure(metrics), height.isFinite, height >= 0 else { return nil }
            heights.withLock { cache in
                if cache.count < 256 { cache[key] = height }
            }
            return height
            #else
            return nil
            #endif
        }

        #if canImport(CoreText) && canImport(CoreGraphics)
        private func measure(_ metrics: DOM.FontMetrics) -> DOM.Float? {
            func measured(_ candidate: Font) -> DOM.Float? {
                guard SVGResourceBudget.spend(512),
                    let face = CGProvider.fontForMetrics(
                        for: candidate,
                        weight: metrics.weight,
                        isItalic: metrics.style != .normal,
                        size: CGFloat(metrics.size)
                    )
                else { return nil }
                let ascent = LayerTree.Builder.browserAscent(of: face, primary: candidate)
                return LayerTree.Builder.normalLineHeight(ascent: ascent, face: face)
            }
            for family in metrics.family {
                guard SVGResourceBudget.spend(64) else { return nil }
                for candidate in makeFonts(with: family, weight: metrics.weight, style: metrics.style) {
                    if let height = measured(candidate) { return height }
                }
            }
            return measured(.name("Times"))
        }
        #endif
    }
}

extension LayerTree.Builder.DocumentFonts {
    func makeFonts(
        with font: DOM.FontFamily,
        weight: Int = 400,
        style: DOM.FontStyle = .normal
    ) -> [LayerTree.TextAttributes.Font] {
        switch font {
        case .name(let name):
            return makeFonts(faceName: name, weight: weight, style: style)
        case .keyword(.serif):
            return [.name("Times")]
        case .keyword(.sansSerif):
            return [.name("Helvetica")]
        case .keyword(.systemUI):
            return [.systemUI]
        case .keyword(.monospace):
            return [.name("Courier")]
        case .keyword(.fantasy):
            return [.name("Papyrus")]
        case .keyword(.cursive):
            return [.name("Apple Chancery")]
        }
    }

    /// The `@font-face` fonts of a family that best match the weight and style, or the family by name
    /// when the document declares none (the renderer then picks the weight and style from the system).
    func makeFonts(
        faceName: String,
        weight: Int = 400,
        style: DOM.FontStyle = .normal
    ) -> [LayerTree.TextAttributes.Font] {
        let candidates = fontFaces.faces(for: faceName)
        guard !candidates.isEmpty else { return [.name(faceName)] }
        guard SVGResourceBudget.spend(128 * candidates.count) else { return [] }
        let faces = LayerTree.Builder.matchFontFaces(candidates, weight: weight, style: style)
        // Stop at the first available source for each matching face. A miss may advance the
        // cascade, while a cancelled or exhausted lookup must stop the entire walk.
        var fonts: [LayerTree.TextAttributes.Font] = []
        for face in faces {
            for source in face.src {
                guard SVGResourceBudget.spend(128) else { return [] }
                guard let font = try? makeFont(for: source) else { continue }
                let synthesis = LayerTree.Builder.makeFontSynthesis(for: face, weight: weight, style: style)
                fonts.append(synthesis.isEmpty ? font : .synthesized(font, synthesis))
                break
            }
        }

        guard !fonts.isEmpty else {
            return [.name(faceName)]
        }
        return fonts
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
