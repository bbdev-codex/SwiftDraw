//
//  Parser.XML.Color.swift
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

extension XMLParser {

    func parseFill(_ data: String) throws -> DOM.Fill {
        if let c = try parseColorHex(data: data) {
            return .color(c)
        } else if let paint = parseNamedPaint(data) {
            return paint
        } else if let paint = try parseURLPaint(data: data) {
            return paint
        } else if let c = try parseColorFunction(data) {
            return .color(c)
        }

        throw Error.invalid
    }

    // SwiftDraw fork change. Normalize all names once. SVG 2 context paints may
    // resolve to a gradient or pattern and cannot be used as color fallbacks.
    private func parseNamedPaint(_ data: String) -> DOM.Fill? {
        let name = data.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch name {
        case "context-fill": return .contextFill
        case "context-stroke": return .contextStroke
        case "currentcolor": return .color(.currentColor)
        case "none", "transparent": return .color(.none)
        default:
            guard let keyword = DOM.Color.Keyword(rawValue: name) else { return nil }
            return .color(.keyword(keyword))
        }
    }

    /// SVG 1.1 §11.2: `<funciri> [ none | currentColor | <color> ]`, the fallback is used when the server does not resolve.
    /// An unreadable fallback (`icc-color(…)`, which browsers do not support) makes the whole value invalid.
    private func parseURLPaint(data: String) throws -> DOM.Fill? {
        var scanner = XMLParser.Scanner(text: data)
        guard data.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("url(") else {
            return nil
        }
        let url = try scanner.scanURLFunction("url")
        if scanner.isEOF {
            return .url(url)
        }
        let remainder = String(data[scanner.currentIndex...])
            .trimmingCharacters(in: .whitespaces)
        guard !remainder.isEmpty else { return .url(url) }
        guard remainder.lowercased().hasPrefix("url(") == false,
            case .color(let fallback)? = try? parseFill(remainder)
        else {
            throw Error.invalid
        }
        return .urlWithFallback(url, fallback)
    }

    // #a5F should be parsed as #aa55FF, #a5F8 as #aa55FF88
    private func padHex(_ data: String) -> String? {
        let chars = data.unicodeScalars.map({ $0 })
        guard chars.count == 3 || chars.count == 4 else { return data }
        return chars.map { "\($0)\($0)" }.joined()
    }

    private func parseColorHex(data: String) throws -> DOM.Color? {
        var scanner = XMLParser.Scanner(text: data)
        guard scanner.scanStringIfPossible("#") else { return nil }
        let hexadecimal = Foundation.CharacterSet(charactersIn: "0123456789ABCDEFabcdef")
        let code = try scanner.scanString(matchingAny: hexadecimal)
        guard
            let paddedCode = padHex(code),
            paddedCode.count == 6 || paddedCode.count == 8,
            let hex = Int(paddedCode, radix: 16)
        else {
            throw Error.invalid
        }

        if paddedCode.count == 8 {
            let r = UInt8((hex >> 24) & 0xff)
            let g = UInt8((hex >> 16) & 0xff)
            let b = UInt8((hex >> 8) & 0xff)
            let a = DOM.Float(hex & 0xff) / 255
            return .rgbi(r, g, b, a)
        }

        let r = UInt8((hex >> 16) & 0xff)
        let g = UInt8((hex >> 8) & 0xff)
        let b = UInt8(hex & 0xff)

        return .hex(r, g, b)
    }
}
