// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM
#if canImport(CoreText)
import CoreText
#endif

extension DOM.UnicodeBidi {
    /// CSS Writing Modes §2.2. SVG spans and XHTML inlines use the same
    /// Unicode controls to enter and leave directional contexts.
    func controls(rtl: Bool, automatic: Bool = false) -> (open: String, close: String)? {
        switch self {
        case .normal: return nil
        case .embed: return (rtl ? "\u{202B}" : "\u{202A}", "\u{202C}")
        case .override: return (rtl ? "\u{202E}" : "\u{202D}", "\u{202C}")
        case .isolateOverride: return (rtl ? "\u{2068}\u{202E}" : "\u{2068}\u{202D}", "\u{202C}\u{2069}")
        case .isolate:
            if automatic { return ("\u{2068}", "\u{2069}") }
            return (rtl ? "\u{2067}" : "\u{2066}", "\u{2069}")
        case .plaintext: return ("\u{2068}", "\u{2069}")
        }
    }
}

extension LayerTree.Builder {
    /// Keep authored and style-generated controls in the line passed to
    /// Core Text. Map its UTF-16 offsets back to visible SVG characters.
    struct TextShapingBuffer {
        private(set) var text = ""
        private(set) var sourceIndices = [Int]()
        private var sourceLength = 0

        mutating func appendControls(_ controls: String) {
            guard !controls.isEmpty else { return }
            if sourceIndices.isEmpty { sourceIndices = Array(0..<sourceLength) }
            sourceIndices.append(contentsOf: repeatElement(-1, count: controls.utf16.count))
            text.append(controls)
        }

        mutating func append(_ value: String) {
            let end = sourceLength + value.utf16.count
            if !sourceIndices.isEmpty { sourceIndices.append(contentsOf: sourceLength..<end) }
            sourceLength = end
            text.append(value)
        }

        mutating func append(_ items: ArraySlice<TextCharacter>) {
            var start = items.startIndex
            for index in items.indices {
                guard let controls = items[index].controls else { continue }
                if start < index { append(String(items[start..<index].map(\.character))) }
                appendControls(controls.before)
                append(String(items[index].character))
                appendControls(controls.after)
                start = index + 1
            }
            if start < items.endIndex { append(String(items[start...].map(\.character))) }
        }

        mutating func finishRun() {
            text.removeAll(keepingCapacity: true)
        }
    }

    /// One scope per embedding or isolate. Color and font changes inside it
    /// share the scope, while adjacent isolated spans stay independent.
    final class TextBidiScope {
        private let parent: TextBidiScope?
        private let depth: Int
        private let controls: (open: String, close: String)

        init(parent: TextBidiScope?, controls: (open: String, close: String)) {
            self.parent = parent
            self.depth = (parent?.depth ?? 0) + 1
            self.controls = controls
        }

        static func transition(from source: TextBidiScope?, to target: TextBidiScope?) -> String {
            var left = source
            var right = target
            var close = ""
            var open = [String]()
            while left !== right {
                if let scope = left, scope.depth >= (right?.depth ?? 0) {
                    close.append(scope.controls.close)
                    left = scope.parent
                } else if let scope = right {
                    open.append(scope.controls.open)
                    right = scope.parent
                }
            }
            return close + open.reversed().joined()
        }
    }

    #if canImport(CoreText)
    private static let rightToLeftCharacters = try? NSRegularExpression(
        pattern: #"[\p{Bidi_Class=R}\p{Bidi_Class=AL}\p{Bidi_Control}]"#
    )

    static func needsBidiParagraph(
        _ chunk: ArraySlice<TextCharacter>,
        direction: DOM.TextDirection,
        mode: DOM.UnicodeBidi
    ) -> Bool {
        guard chunk.first?.style !== chunk.last?.style else { return false }
        if direction == .rtl || mode != .normal
            || chunk.contains(where: { $0.style.scope != nil || $0.controls != nil })
        {
            return true
        }
        // Avoid attributed layout for ordinary multi-style Latin and CJK labels.
        guard chunk.contains(where: { $0.character.unicodeScalars.contains { $0.value >= 0x0590 } }) else {
            return false
        }
        guard let rightToLeftCharacters else { return true }
        let string = String(chunk.map(\.character))
        return rightToLeftCharacters.firstMatch(in: string, range: NSRange(location: 0, length: string.utf16.count))
            != nil
    }

    private static let fontIndexKey = NSAttributedString.Key("SwiftDrawInlineFont")

    /// A bold number between two Arabic words changes font twice, but has only
    /// one position in the paragraph's reading order. Resolve the whole chunk
    /// with Core Text, keeping SVG paint and offsets outside the shaper.
    func makeBidiParagraph(
        _ chunk: ArraySlice<TextCharacter>,
        direction: DOM.TextDirection,
        mode: DOM.UnicodeBidi,
        kerning: Bool
    ) -> [ShapedRun]? {
        let rtl = direction == .rtl
        let paragraph = Self.textParagraphStyle(mode == .plaintext ? .natural : (rtl ? .rightToLeft : .leftToRight))
        let line = NSMutableAttributedString(string: "")
        var fonts = [CGProvider.SyntheticFont]()
        var previous: (LayerTree.TextAttributes, Bool)?
        var attributes = [NSAttributedString.Key: Any]()
        var buffer = TextShapingBuffer()
        func flush() {
            guard !buffer.text.isEmpty else { return }
            let span = NSAttributedString(string: buffer.text, attributes: attributes)
            line.append(fonts.last?.subsets?.select(in: span) ?? span)
            buffer.finishRun()
        }

        var scope: TextBidiScope?
        var start = chunk.startIndex
        while start < chunk.endIndex {
            guard !Task.isCancelled else { return nil }
            let style = chunk[start].style
            let end = chunk[(start + 1)...].firstIndex { $0.style !== style } ?? chunk.endIndex
            let ligatures = style.state.letterSpacing == 0
            var key = makeTextAttributes(with: style.state)
            key.color = .none
            key.anchor = .start
            key.baseline = .auto
            key.direction = .ltr
            key.unicodeBidi = .normal
            if previous?.0 != key || previous?.1 != ligatures {
                guard SVGResourceBudget.spend(256) else { return nil }
                flush()
                let font = CGProvider.createFont(for: key)
                attributes = [
                    .init(kCTFontAttributeName as String): font.font,
                    .init(kCTParagraphStyleAttributeName as String): paragraph,
                    Self.fontIndexKey: NSNumber(value: fonts.count),
                ]
                if let language = key.language { attributes[.init(kCTLanguageAttributeName as String)] = language }
                if !kerning { attributes[.init(kCTKernAttributeName as String)] = 0 }
                if !ligatures { attributes[.init(kCTLigatureAttributeName as String)] = 0 }
                fonts.append(font)
                previous = (key, ligatures)
            }

            // A paragraph boundary terminates any scopes still open at its
            // end. Reopen the active scopes when an absolute x or y starts a
            // new chunk. Controls never consume authored positioning values.
            var controls = ""
            if start == chunk.startIndex, mode == .override || mode == .isolateOverride {
                controls = mode.controls(rtl: rtl)?.open ?? ""
            }
            controls += TextBidiScope.transition(from: scope, to: style.scope)
            scope = style.scope
            if !controls.isEmpty {
                guard SVGResourceBudget.spend(16 * controls.utf16.count) else { return nil }
                buffer.appendControls(controls)
            }
            buffer.append(chunk[start..<end])
            start = end
        }
        flush()
        guard let first = fonts.first,
            let typesetter = CTTypesetterCreateWithAttributedStringAndOptions(
                CGProvider.FontSubsets.preservingLetters(in: line),
                nil
            )
        else {
            if chunk.contains(where: { !$0.state.fullyTransparent }) {
                LogSink.missingContent("Core Text declined to shape an SVG text chunk")
            }
            return nil
        }
        let shaped = CTTypesetterCreateLine(typesetter, CFRange(location: 0, length: line.length))
        return Self.shapedRuns(shaped, sourceIndices: buffer.sourceIndices) { attributes in
            guard let index = (attributes[Self.fontIndexKey.rawValue] as? NSNumber)?.intValue,
                fonts.indices.contains(index)
            else { return first }
            return fonts[index]
        }
    }

    static func textParagraphStyle(_ direction: CTWritingDirection) -> CTParagraphStyle {
        var writing = direction
        return withUnsafePointer(to: &writing) { value in
            var setting = CTParagraphStyleSetting(
                spec: .baseWritingDirection,
                valueSize: MemoryLayout<CTWritingDirection>.size,
                value: value
            )
            return CTParagraphStyleCreate(&setting, 1)
        }
    }
    #endif
}
