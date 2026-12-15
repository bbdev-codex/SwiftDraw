// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreText)
import CoreGraphics
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct LayerTreeTextRangeTests {
    @Test(
        arguments: [
            #"<text letter-spacing="1e38em" textLength="100">ABC</text>"#,
            #"<text letter-spacing="2e38" textLength="100">ABCD</text>"#,
            #"<text font-size="1" textLength="3e38" lengthAdjust="spacingAndGlyphs">.</text>"#,
            #"<g font-size="1e30"><text font-size="1e10em">ABC</text></g>"#,
            #"<text x="1e38" dx="1e38 1e38 1e38 1e38">ABCD</text>"#,
            #"<text dy="2e38 2e38">AB</text>"#,
            #"<text y="-2e38"><tspan baseline-shift="2e38">A</tspan></text>"#,
            #"<text><tspan baseline-shift="1e38em">A</tspan></text>"#,
            #"<text writing-mode="vertical-rl" x="2e38"><tspan baseline-shift="2e38">A</tspan></text>"#,
            #"<text dy="-2e38"><textPath path="M0 10H80" baseline-shift="2e38">A</textPath></text>"#,
            #"<text x="2e38" dx="0 -3e38 3e38">ABC</text>"#,
            #"<text y="-2e38" dy="0 2e38 2e38">ABC</text>"#,
            #"<text><textPath path="M0 10H80" word-spacing="1e38em">A B</textPath></text>"#,
        ]
    )
    func overflowAfterUnitResolutionOmitsOnlyTheInvalidLabel(_ body: String) throws {
        let xml = """
            <svg width="140" height="80">
              \(body)
              <text x="10" y="50">Valid</text>
            </svg>
            """
        let issues = Mutex([SVG.Diagnostic]())
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted) { issue in
            issues.withLock { $0.append(issue) }
        }
        #expect(issues.copy() == [.missingContent("SVG text layout exceeded the coordinate range")])
        #expect(svg.commands.allPaths.count == 1)
        #expect(svg.commands.allPaths.first?.boundingBox.isEmpty == false)
    }
}
#endif
