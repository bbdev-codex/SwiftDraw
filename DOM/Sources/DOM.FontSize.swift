//
//  DOM.FontSize.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 17/11/26.
//  Copyright 2026 Simon Whitty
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

    /// CSS `font-size` as specified (CSS Fonts 4 §2.5). Relative values are resolved against the
    /// parent's computed font-size by `resolved(inheriting:)` while cascading.
    enum FontSize: Hashable, Sendable {
        /// An absolute size in px (units already applied)
        case length(Float)
        /// A multiple of the parent's font-size: `em`, or `%` / 100
        case relative(Float)
        /// A multiple of the parent's x-height, taken as half its font-size (CSS 2.1 §4.3.2)
        case ex(Float)
        // SwiftDraw fork change. Resolve document units at the point of use.
        case document(DocumentLength)
        /// `clamp(16px, 4vw, 32px)` or another function that needs the document to resolve its terms
        case calculation(String)
        case keyword(Keyword)
        case larger
        case smaller

        /// `<absolute-size>`
        package enum Keyword: String, Hashable, Sendable, CaseIterable {
            case xxSmall = "xx-small"
            case xSmall = "x-small"
            case small
            case medium
            case large
            case xLarge = "x-large"
            case xxLarge = "xx-large"
            case xxxLarge = "xxx-large"

            /// The sizes browsers use when `medium` is 16px (CSS Fonts 4 §2.5.1 scaling factors, rounded).
            package var size: Float {
                switch self {
                case .xxSmall: return 9
                case .xSmall: return 10
                case .small: return 13
                case .medium: return 16
                case .large: return 18
                case .xLarge: return 24
                case .xxLarge: return 32
                case .xxxLarge: return 48
                }
            }
        }

        /// The initial value, `medium`, as in Chrome and Safari
        package static let initial: Float = 16

        /// The ratio between adjacent sizes used by `larger` and `smaller` (CSS 2.1 §15.7)
        package static let scale: Float = 1.2

        /// Parses `<absolute-size> | <relative-size> | <length-percentage [0,∞]>`.
        /// Negative sizes are invalid (nil), so the declaration is ignored.
        package init?(_ text: String) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch value {
            case "larger": self = .larger; return
            case "smaller": self = .smaller; return
            default: ()
            }
            if let keyword = Keyword(rawValue: value) {
                self = .keyword(keyword)
                return
            }

            if XMLParser.CSSMath.isUsed(in: value) {
                let valid = XMLParser.CSSMath.evaluate(value) { number, unit in
                    Self("1\(unit)").map { _ in number }
                }
                guard valid != nil else { return nil }
                self = .calculation(value)
                return
            }

            var scanner = XMLParser.Scanner(text: value)
            scanner.scanner.charactersToBeSkipped = nil
            guard let number = try? scanner.scanDouble(), number.isFinite, number >= 0 else {
                return nil
            }
            if scanner.scanStringIfPossible("%") {
                self = .relative(Float(number / 100))
            } else {
                switch scanner.scanUnit() {
                case .em: self = .relative(Float(number))
                case .ex: self = .ex(Float(number))
                case let unit?:
                    let size = Float(number.apply(unit: unit))
                    guard size.isFinite else { return nil }
                    self = .length(size)
                case nil:
                    if let unit = scanner.scanDocumentUnit() {
                        self = .document(DocumentLength(value: Float(number), unit: unit))
                    } else {
                        self = .length(Float(number))
                    }
                }
            }
            guard scanner.isEOF else { return nil }
        }

        /// The computed font-size in px, given the parent's computed font-size.
        package func resolved(inheriting parent: Float, document: DocumentLengths = .init()) -> Float {
            checkedSize(inheriting: .init(size: parent), document: document) ?? parent
        }

        /// A failed computation may use the inherited size for geometry. Text
        /// layout needs to distinguish that failure from an explicit size.
        package func checkedSize(inheriting parent: FontMetrics, document: DocumentLengths) -> Float? {
            let value: Float =
                switch self {
                case .length(let size): size
                case .relative(let factor): factor * parent.size
                case .ex(let factor): document.resolve(Double(factor), in: .ex, font: parent) ?? .infinity
                case .document(let length): length.resolve(in: document, font: parent) ?? .infinity
                case .calculation(let text): Self.evaluate(text, parent: parent, document: document) ?? .infinity
                case .keyword(let keyword): keyword.size
                case .larger: parent.size * Self.scale
                case .smaller: parent.size / Self.scale
                }
            return value.isFinite ? value : nil
        }

        private static func evaluate(_ text: String, parent: FontMetrics, document: DocumentLengths) -> Float? {
            XMLParser.CSSMath.evaluate(text) { number, unit in
                // a term can be negative, unlike a size
                let size = Self("\(abs(number))\(unit)")?.checkedSize(inheriting: parent, document: document)
                return size.map { number < 0 ? -Double($0) : Double($0) }
            }.map { max(0, Float($0)) }
        }
    }
}

extension DOM.FontSize: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    package init(floatLiteral value: Float) {
        self = .length(value)
    }

    package init(integerLiteral value: Int) {
        self = .length(Float(value))
    }
}
