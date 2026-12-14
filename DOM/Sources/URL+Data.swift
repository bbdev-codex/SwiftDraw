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
        let content = absoluteString.dropFirst(5)
        guard let comma = content.firstIndex(of: ","),
            let separator = content[..<comma].firstIndex(of: ";"),
            content[..<comma].suffix(7).lowercased() == ";base64"
        else { return nil }

        let payload = content[content.index(after: comma)...]
        let count = payload.utf8.count
        guard count > 0, count.isMultiple(of: 4) else { return nil }
        let padding = payload.hasSuffix("==") ? 2 : (payload.hasSuffix("=") ? 1 : 0)
        let decodedCount = (count / 4) * 3 - padding
        guard SVGResourceBudget.consume(.embeddedBytes, decodedCount),
            let data = Data(base64Encoded: String(payload)), data.count == decodedCount
        else { return nil }
        let mime = content[..<separator].lowercased()
        if !mime.isEmpty { return (mime, data) }
        // Some exporters omit the media type for a base64 JPEG. Only infer known raster formats.
        guard let type = data.embeddedRasterMIMEType else { return nil }
        return (type, data)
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
