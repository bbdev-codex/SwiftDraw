//
//  URL+Data.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 28/2/17.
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

package extension URL {

    // SwiftDraw fork change. Only a data URL can supply embedded bytes. No resource resolvers or
    // relative URL lookups are involved, even when a remote URL contains the string "data:".
    init?(maybeData string: String) {
        guard string.prefix(5).lowercased() == "data:" else {
            self.init(string: string)
            return
        }
        // Only base64 is whitespace-insensitive. A percent-encoded SVG may contain literal spaces
        // in its XML, font names or text. Preserve them on systems with strict URL initializers.
        if let comma = string.utf8.firstIndex(of: 44), string[..<comma].suffix(7).lowercased() != ";base64" {
            let escaped = string.replacingOccurrences(of: " ", with: "%20")
            self.init(string: escaped)
            return
        }
        let bytes = string.utf8
        func isWhitespace(_ byte: UInt8) -> Bool { byte == 9 || byte == 10 || byte == 13 || byte == 32 }
        if bytes.contains(where: isWhitespace) {
            self.init(string: String(decoding: bytes.filter { !isWhitespace($0) }, as: UTF8.self))
        } else {
            self.init(string: string)
        }
    }

    var isDataURL: Bool {
        scheme?.lowercased() == "data"
    }

    var decodedData: (mimeType: String, data: Data)? {
        guard isDataURL else { return nil }
        // SwiftDraw fork change. Bound the scan before looking for a delimiter or
        // unescaping the payload. Malformed URLs can fail before any bytes decode.
        let source = absoluteString
        guard SVGResourceBudget.spend(1 + source.utf8.count / 16) else { return nil }
        let content = source.dropFirst(5)
        guard let comma = content.utf8.firstIndex(of: 44) else { return nil }
        let header = content[..<comma]
        let mime = header.prefix { $0 != ";" }.lowercased()
        let raw = content[content.index(after: comma)...]
        let payload = raw[..<(raw.utf8.firstIndex(of: 35) ?? raw.endIndex)]
        guard !payload.isEmpty else { return nil }
        if header.suffix(7).lowercased() != ";base64" {
            guard mime == "image/svg+xml" else { return nil }
            // Reserve the exact byte count before allocating the decoded string. A literal plus
            // in path data is a plus, since a data URL is not a form-encoded query.
            let escapes = payload.utf8.reduce(0) { $0 + ($1 == 37 ? 1 : 0) }
            let count = payload.utf8.count - 2 * escapes
            guard count > 0, SVGResourceBudget.consume(.embeddedBytes, count),
                let xml = payload.removingPercentEncoding, xml.utf8.count == count
            else { return nil }
            return (mime, Data(xml.utf8))
        }

        let encoded: String
        if payload.utf8.contains(37) {
            guard let unescaped = payload.removingPercentEncoding else { return nil }
            encoded = unescaped
        } else {
            encoded = String(payload)
        }
        let count = encoded.utf8.count
        guard count > 0, count.isMultiple(of: 4) else { return nil }
        let padding = encoded.hasSuffix("==") ? 2 : (encoded.hasSuffix("=") ? 1 : 0)
        let decodedCount = (count / 4) * 3 - padding
        guard !encoded.utf8.dropLast(padding).contains(61), SVGResourceBudget.consume(.embeddedBytes, decodedCount),
            let data = Data(base64Encoded: encoded), data.count == decodedCount
        else { return nil }
        if !mime.isEmpty { return (mime, data) }
        // An omitted media type is common in exports. XML candidates still require a valid SVG
        // root in the checked parser. Never hand them to an ambient system image loader.
        if let type = data.embeddedRasterMIMEType { return (type, data) }
        if data.isGzip { return ("image/svg+xml", data) }
        let bytes = data.starts(with: [0xef, 0xbb, 0xbf]) ? data.dropFirst(3) : data[...]
        let initial = bytes.first { ![9, 10, 13, 32].contains($0) }
        return initial == 60 ? ("image/svg+xml", data) : nil
    }
}

package extension Data {
    var embeddedRasterMIMEType: String? {
        if starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return "image/png" }
        if starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if starts(with: "GIF87a".utf8) || starts(with: "GIF89a".utf8) { return "image/gif" }
        if starts(with: "RIFF".utf8), dropFirst(8).starts(with: "WEBP".utf8) { return "image/webp" }
        if dropFirst(4).starts(with: "ftyp".utf8) {
            let brands = dropFirst(8).prefix(64)
            if brands.range(of: Data("avif".utf8)) != nil || brands.range(of: Data("avis".utf8)) != nil {
                return "image/avif"
            }
        }
        return nil
    }
}
