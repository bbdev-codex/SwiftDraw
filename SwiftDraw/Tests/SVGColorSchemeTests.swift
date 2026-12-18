// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import SwiftDraw
import Testing

struct SVGColorSchemeTests {
    private static let source = """
        <svg xmlns="http://www.w3.org/2000/svg" width="20" height="10">
          <style>
            .a { fill: #0f0 }
            @media (prefers-color-scheme: dark) { .a { fill: #00f } }
            .b { fill: light-dark(#0f0, #00f) }
          </style>
          <rect class="a" width="10" height="10"/>
          <rect class="b" x="10" width="10" height="10"/>
        </svg>
        """

    /// An image draws for the same scheme as the document that shows it.
    private static let embedded =
        #"<image width="20" height="10" href="data:image/svg+xml;base64,\#(Data(source.utf8).base64EncodedString())"/>"#

    @Test(arguments: [source, embedded])
    func optionChoosesTheRules(_ body: String) throws {
        for (options, color) in [(SVG.Options.default, [0, 255, 0, 255]), (.darkColorScheme, [0, 0, 255, 255])] {
            let picture = try DrawnPicture(body, attributes: #"width="20" height="10""#, options: options)
            #expect(picture[5, 5].map(Int.init) == color)
            #expect(picture[15, 5].map(Int.init) == color)
        }
    }

    @Test
    func optionAppliesToCheckedLoading() throws {
        let data = Data(Self.source.utf8)
        let light = try SVG(parsing: data, limits: .untrusted)
        let dark = try SVG(parsing: data, options: .darkColorScheme, limits: .untrusted)
        #expect(light != dark)
        #expect(try dark == SVG(parsing: data, options: .darkColorScheme, limits: .untrusted))
    }
}
#endif
