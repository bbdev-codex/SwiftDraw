//
//  DOM.ConditionalProcessing.swift
//  SwiftDraw
//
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

// SwiftDraw fork change. Evaluate XHTML support for native labels.

import Foundation

package extension DOM.GraphicsElement {

    /// SVG 2 §5.8.4: whether the conditional processing attributes evaluate to true for a user
    /// whose preferred languages are `languages` (BCP 47 tags, most preferred first).
    /// An element that fails is not rendered, and is passed over by a `<switch>`.
    func passesConditions(languages: [String]) -> Bool {
        if let requiredExtensions {
            // Only a foreignObject with a native label can satisfy an XHTML requirement.
            // Each instance can revisit the same rejected branch. Charge the scan
            // before splitting, and keep only one token at a time.
            guard SVGResourceBudget.spend(requiredExtensions.utf8.count), self is DOM.ForeignObject else {
                return false
            }
            var rest = requiredExtensions.drop(while: \.isWhitespace)
            guard !rest.isEmpty else { return false }
            while !rest.isEmpty {
                let end = rest.firstIndex(where: \.isWhitespace) ?? rest.endIndex
                guard rest[..<end] == DOM.ForeignObject.xhtml else { return false }
                rest = rest[end...].drop(while: \.isWhitespace)
            }
        }
        guard let systemLanguage else { return true }
        return SVGResourceBudget.spend(systemLanguage.utf8.count)
            && DOM.matchesSystemLanguage(systemLanguage, languages: languages)
    }
}

package extension DOM {

    /// `systemLanguage` is a comma-separated list of BCP 47 tags, true when any tag shares its primary
    /// language subtag with one of `languages`, ignoring case. As in browsers and resvg, `en-GB` matches a
    /// user preferring `en-US`, rather than SVG 2's stricter prefix match. An empty list is false.
    static func matchesSystemLanguage(_ value: String, languages: [String]) -> Bool {
        let preferred = Set(languages.compactMap(primaryLanguageSubtag))
        var remaining = value[...]
        while !remaining.isEmpty {
            let end = remaining.firstIndex(of: ",") ?? remaining.endIndex
            if let tag = primaryLanguageSubtag(String(remaining[..<end])), preferred.contains(tag) { return true }
            remaining = remaining[end...].dropFirst()
        }
        return false
    }

    /// The lowercased primary language subtag of a BCP 47 tag (`en` of `en-US`), accepting `_` as
    /// used by POSIX locales; nil when empty.
    static func primaryLanguageSubtag(_ tag: String) -> String? {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let primary = trimmed.split(maxSplits: 1, whereSeparator: { $0 == "-" || $0 == "_" }).first,
            !primary.isEmpty
        else { return nil }
        return primary.lowercased()
    }
}
