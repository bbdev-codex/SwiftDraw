// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreText)
import CoreText
import Foundation
import Testing
@testable import SwiftDraw

struct SVGLocalFontTests {
    @Test
    func renderingDoesNotActivateFontsOnDemand() {
        #expect(CGProvider.localFontOptions.contains(.preventAutoActivation))
        if #available(macOS 13, *) {
            #expect(CGProvider.localFontOptions.contains(.preventAutoDownload))
        }
        #expect(CGProvider.installedFontPostScriptName("Missing-SwiftDraw-Local-123") == nil)
        #expect(CGProvider.installedFontPostScriptName("Helvetica") != nil)
    }

    @Test
    func unknownAndOptionalFamiliesUseInstalledFallbacks() throws {
        let svg = try #require(
            SVG(
                xml: """
                    <svg width="320" height="40">
                      <style>@font-face { font-family: Caption; src: local("Missing-SwiftDraw-Local-123"); }</style>
                      <text x="10" y="28" font-family="Caption, Osaka, Helvetica, sans-serif">North · 北</text>
                    </svg>
                    """
            )
        )
        #expect(!svg.commands.isEmpty)
    }
}
#endif
