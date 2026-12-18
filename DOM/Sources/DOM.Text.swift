//
//  DOM.Text.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 31/12/16.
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

import Foundation

package extension DOM {

    /// SwiftDraw fork change. CSS Writing Modes 3 §3.1. Keep the older SVG aliases
    /// independent of inline direction, which is set by the direction property.
    enum WritingMode: String, Sendable {
        case horizontal = "horizontal-tb"
        case verticalRL = "vertical-rl"
        case verticalLR = "vertical-lr"

        init?(css: String) {
            switch XMLParser.Attributes.removingImportant(from: css)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            {
            case "horizontal-tb", "lr", "lr-tb", "rl", "rl-tb", "initial": self = .horizontal
            case "vertical-rl", "tb", "tb-rl": self = .verticalRL
            case "vertical-lr": self = .verticalLR
            default: return nil
            }
        }
    }

    enum TextOrientation: String, Sendable {
        case mixed
        case upright
        case sideways

        init?(css: String) {
            switch XMLParser.Attributes.removingImportant(from: css)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            {
            case "mixed", "initial": self = .mixed
            case "upright": self = .upright
            case "sideways", "sideways-right": self = .sideways
            default: return nil
            }
        }

        /// CSS Writing Modes 3 §5.1.3. Other angles are invalid for this legacy alias.
        init?(legacy: String) {
            switch XMLParser.Attributes.removingImportant(from: legacy)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            {
            case "auto": self = .mixed
            case "0", "0deg": self = .upright
            case "90", "90deg": self = .sideways
            default: return nil
            }
        }
    }

    /// SwiftDraw fork change. An explicit empty set resets the same element's cascade.
    struct TextDecoration: OptionSet, Sendable {
        package let rawValue: UInt8
        package init(rawValue: UInt8) { self.rawValue = rawValue }
        package static let underline = Self(rawValue: 1)
        package static let overline = Self(rawValue: 2)
        package static let lineThrough = Self(rawValue: 4)

        init?(css: String) {
            let value = XMLParser.Attributes.removingImportant(from: css)
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if value == "none" {
                self = []
                return
            }
            var lines = Self()
            let tokens = DOM.StyleSheet.ComplexSelector.splitTopLevel(
                value.split(whereSeparator: \.isWhitespace).joined(separator: " "),
                separator: " "
            )
            for token in tokens {
                let line: Self
                switch token {
                case "underline": line = .underline
                case "overline": line = .overline
                case "line-through": line = .lineThrough
                default:
                    guard Self.isAppearance(token) else { return nil }
                    line = []
                }
                if !line.isEmpty, !lines.insert(line).inserted { return nil }
            }
            guard !lines.isEmpty else { return nil }
            self = lines
        }

        /// SwiftDraw fork change. The shorthand can add a style, a thickness and a colour (CSS Text Decoration 4 §2).
        /// Every line is drawn solid in the paint of its text, as WebKit draws those of SVG text.
        private static func isAppearance(_ token: String) -> Bool {
            switch token {
            case "none": false
            case "solid", "double", "dotted", "dashed", "wavy", "blink", "auto", "from-font", "currentcolor": true
            default: XMLParser.CSSMath.isLength(token) || (try? XMLParser().parseFill(token).getColor()) != nil
            }
        }
    }

    /// SwiftDraw fork change. `text-transform` (CSS Text 3 §2.1) without the width and kana forms.
    enum TextTransform: String, Sendable {
        case none, uppercase, lowercase, capitalize

        init?(css: String) {
            let value = XMLParser.Attributes.removingImportant(from: css)
            self.init(rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }

        /// - Parameter continuesWord: whether a letter before the text belongs to the same word, updated for the next one
        func applied(to text: String, continuesWord: inout Bool) -> String {
            defer {
                if let last = text.last { continuesWord = Self.isInWord(last) }
            }
            switch self {
            case .none: return text
            case .uppercase: return text.uppercased()
            case .lowercase: return text.lowercased()
            case .capitalize:
                var result = ""
                var isInWord = continuesWord
                for character in text {
                    if !isInWord, character.isLetter {
                        result.append(character.unicodeScalars.first!.properties.titlecaseMapping)
                        result.unicodeScalars.append(contentsOf: character.unicodeScalars.dropFirst())
                    } else {
                        result.append(character)
                    }
                    isInWord = Self.isInWord(character)
                }
                return result
            }
        }

        /// The letters, digits and marks that UAX #29 keeps together
        private static func isInWord(_ character: Character) -> Bool {
            character.isLetter || character.isNumber || "'’_.".contains(character)
        }
    }

    final class Text: GraphicsElement {
        package var x: Coordinate?
        package var y: Coordinate?
        /// Every value of `x` and `y`, one per character (SVG 1.1 §10.4); `x` and `y` are the first.
        package var xList: [Coordinate] = []
        package var yList: [Coordinate] = []
        /// `dx` and `dy`, one per character
        package var dxList: [Coordinate] = []
        package var dyList: [Coordinate] = []
        /// `rotate` in degrees, one per character; the last value applies to the remaining characters
        package var rotateList: [Float] = []
        /// `textLength` and `lengthAdjust`: the advance the text is fitted to
        package var textLength: Coordinate?
        package var lengthAdjust: LengthAdjust?
        /// The characters of the text: the plain text of `runs`
        package var value: String
        /// The character data and `<tspan>` children, in document order, with white space already
        /// collapsed. Text built from `value` alone is a single run.
        package var runs: [TextRun]
        /// SwiftDraw fork change. Keep the source order of straight and curved sections.
        /// Ordinary text uses only runs. A section can start a different path or leave one.
        package enum Section {
            case inline([TextRun])
            case path(TextPath)

            package var runs: [TextRun] {
                switch self {
                case .inline(let runs): return runs
                case .path(let path): return path.runs
                }
            }
        }

        package var sections = [Section]()
        /// Missing geometry and references must not split a line or consume character positions.
        /// Keep the runs separately until the renderer knows whether the label is visible.
        package var omittedSections = [Section]()
        package var textPath: TextPath? {
            for section in sections {
                if case .path(let path) = section { return path }
            }
            return nil
        }

        package init(x: Coordinate? = nil, y: Coordinate? = nil, value: String) {
            self.x = x
            self.y = y
            self.value = value
            self.runs = [.text(value)]
        }

        package init(runs: [TextRun]) {
            self.value = TextRun.plainText(of: runs)
            self.runs = runs
        }
    }

    /// SVG 1.1 §10.13 `<textPath>`: text laid out along the path `href` references, or (SVG 2) its own `path`.
    final class TextPath: GraphicsElement {
        package var href: URL?
        package var path: Path?
        package var startOffset: Offset?
        package var side: Side?
        package var textLength: Coordinate?
        package var lengthAdjust: LengthAdjust?
        package var runs: [TextRun]

        package init(href: URL? = nil, runs: [TextRun] = []) {
            self.href = href
            self.runs = runs
        }

        /// `startOffset`: a distance along the path, or a percentage of its length
        package enum Offset: Equatable {
            case length(Float)
            case percentage(Float)
        }

        package enum Side: String {
            case left
            case right
        }
    }

    /// A `<tspan>` within text content: its own presentation attributes over its runs.
    final class TextSpan: GraphicsElement {
        package var runs: [TextRun]
        /// An unresolved tref differs from a successful reference to empty text.
        package var unresolvedReference = false
        /// Absolute `x` and `y`, relative `dx` and `dy`, and `rotate`: lists with one value per character
        /// (SVG 2 §11.5.2). They override the lists of the span's ancestors for its own characters.
        /// An absolute position starts a new text chunk.
        package var xList: [Coordinate] = []
        package var yList: [Coordinate] = []
        package var dxList: [Coordinate] = []
        package var dyList: [Coordinate] = []
        package var rotateList: [Float] = []
        /// `textLength` and `lengthAdjust`: the advance the span's characters are fitted to
        package var textLength: Coordinate?
        package var lengthAdjust: LengthAdjust?
        /// `xml:space` or CSS `white-space` in effect on the span; nil is that of the text around it
        package var whiteSpace: WhiteSpace?

        package init(runs: [TextRun] = []) {
            self.runs = runs
        }
    }

    /// SVG 2 §11.5.4 `lengthAdjust`: how text is fitted to its `textLength`
    enum LengthAdjust: String {
        /// the space between the characters changes
        case spacing
        /// the glyphs are stretched or squeezed horizontally too
        case spacingAndGlyphs
    }

    /// How white space in character data is handled: `xml:space="default"` (CSS `white-space: normal`)
    /// collapses it, `xml:space="preserve"` (`white-space: pre`) keeps every space.
    enum WhiteSpace: Equatable, Sendable {
        case collapse
        case preserve

        init?(css: String) {
            switch css.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "pre", "pre-wrap", "break-spaces": self = .preserve
            case "normal", "nowrap", "pre-line": self = .collapse
            default: return nil
            }
        }
    }

    /// Character data and `<tspan>` elements, in document order
    enum TextRun {
        case text(String)
        case span(TextSpan)
        // SwiftDraw fork change. A separator at the end of an inline section belongs to
        // the preceding text chunk, in its original style, if the next path participates.
        case spaceBeforePath(TextPath)
    }

    final class Anchor: GraphicsElement, ContainerElement {
        package var href: URL?
        package var childElements = [GraphicsElement]()

        // SwiftDraw fork change. Links outside text are ordinary grouping elements.
        deinit { DOM.releaseChildren(&childElements) }
    }
}
