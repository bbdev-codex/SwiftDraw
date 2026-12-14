// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import SwiftDraw
import Testing

// Compile as a client with member import visibility. Do not rely on a separate import of the DOM.
struct SVGClientTests {
    @Test
    func publicDiagnosticCasesAreVisible() throws {
        let data = Data("<svg width='8' height='8'><unknown/></svg>".utf8)
        let svg = try SVG(parsing: data) { issue in
            guard case .unsupportedElement("unknown", _, _) = issue else {
                Issue.record("Unexpected diagnostic")
                return
            }
        }
        #expect(svg.size == CGSize(width: 8, height: 8))
        #expect(SVG.Diagnostic.missingContent("label") != .warning("label"))
    }
}
#endif
