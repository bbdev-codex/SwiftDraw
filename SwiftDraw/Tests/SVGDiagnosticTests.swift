// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import SwiftDraw
import SwiftDrawDOM
import Testing

struct SVGDiagnosticTests {
    @Test
    func rootMetadata() throws {
        let xml = """
            <svg width="30" height="20">
              <g><title>Shape</title><desc>Ignore me</desc></g>
              <title>  Pulse &amp; timing </title>
              <desc>Rate per
              minute, bpm. 心率</desc>
              <title>Ignored</title>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8))
        #expect(svg.title == "Pulse & timing")
        #expect(svg.scaled(2).accessibilityDescription == "Rate per minute, bpm. 心率")
    }

    @Test
    func parseErrorsDoNotRequireLogStringParsing() throws {
        let xml = "<svg width='30' height='20'>\n<rect></svg>"
        do {
            _ = try SVG(parsing: Data(xml.utf8))
            Issue.record("Accepted invalid XML")
        } catch SVG.ParseError.invalidDocument(let line, let column) {
            #expect(line == 2)
            #expect(column != nil)
        }
    }

    @Test
    func recoverableIssuesIncludeElementAndLocation() throws {
        let xml = """
            <svg width="30" height="20">
              <defs><linearGradient id="a" /></defs><title>Graph</title>
              <unknown/>
              <path d="not path data"/>
              <rect width="2" height="2"/>
            </svg>
            """
        let received = Mutex([SVG.Diagnostic]())
        let svg = try SVG(parsing: Data(xml.utf8)) { diagnostic in
            received.withLock { $0.append(diagnostic) }
        }
        #expect(svg.size.width == 30)
        let events = received.copy()
        try #require(events.count == 2)
        guard case .unsupportedElement("unknown", 3, _) = events[0],
            case .invalidElement("path", 4, _) = events[1]
        else {
            Issue.record("Unexpected diagnostics: \(events)")
            return
        }
    }

    @Test
    func concurrentLoadsAreIsolated() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<24 {
                group.addTask {
                    let tag = "unknown\(index)"
                    let xml = "<svg width='8' height='4'><\(tag)/></svg>"
                    let received = Mutex([SVG.Diagnostic]())
                    _ = try SVG(parsing: Data(xml.utf8)) { diagnostic in
                        received.withLock { $0.append(diagnostic) }
                    }
                    let events = received.copy()
                    try #require(events.count == 1)
                    guard case .unsupportedElement(let name, _, _) = events[0] else {
                        Issue.record("Unexpected diagnostic: \(events)")
                        return
                    }
                    #expect(name == tag)
                }
            }
            try await group.waitForAll()
        }
    }
}
#endif
