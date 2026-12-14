// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import Foundation
import SwiftDraw
import SwiftDrawDOM
import Testing

struct SVGDiagnosticTests {
    @Test
    func diagnosticCodesAndCountsNeverIncludeTheSource() throws {
        let privateText = "private-content"
        let cases: [(SVG.Diagnostic, SVG.Diagnostic.Code, Log.Level)] = [
            (.information(privateText), .information, .info),
            (.warning(privateText), .warning, .warning),
            (.error(privateText), .error, .error),
            (.missingContent(privateText), .missingContent, .error),
            (.unsupportedElement(name: privateText, line: nil, column: nil), .unsupportedElement, .warning),
            (.invalidElement(name: privateText, line: 10, column: 20), .invalidElement, .error),
        ]
        let report = SVG.DiagnosticCounts()
        #expect(report.counts.isEmpty)
        for (issue, code, level) in cases {
            #expect(issue.code == code)
            #expect(issue.level == level)
            #expect(!issue.code.rawValue.contains(privateText))
            #expect(report[code] == 0)
            report.record(issue)
        }
        let snapshot = report.counts
        DispatchQueue.concurrentPerform(iterations: 480) { i in
            report.record(cases[i % cases.count].0)
        }
        #expect(snapshot.count == SVG.Diagnostic.Code.allCases.count)
        #expect(report.counts.count == snapshot.count)
        for code in SVG.Diagnostic.Code.allCases {
            #expect(snapshot[code] == 1)
            #expect(report[code] == 81)
        }
    }

    @Test
    func perLoadCountsDistinguishSkippedMarkupAndMissingArtwork() throws {
        let unknown = String(repeating: "<unexpected/>", count: 60)
        let xml =
            "<svg width='30' height='20'>\(unknown)<path d='bad'/><image width='10' height='10' href='data:image/png;base64,AAAA'/></svg>"
        let report = SVG.DiagnosticCounts()
        _ = try SVG(parsingXML: xml, limits: .untrusted, diagnostics: report.record)
        #expect(report[.unsupportedElement] == 60)
        #expect(report[.invalidElement] == 1)
        #expect(report[.missingContent] == 1)
        #expect(report.counts.count == 3)
    }

    @Test
    func missingBitmapDiagnosticFollowsVisibleContentAndCacheLifetime() throws {
        let xml = """
            <svg width="80" height="20">
              <defs>
                <image id="bad" width="10" height="10" href="data:image/png;base64,AAAA"/>
              </defs>
              <image width="10" height="10" visibility="hidden" href="data:image/png;base64,AAAB"/>
              <image width="0" height="10" href="data:image/png;base64,AAAC"/>
              <use href="#bad" x="20"/>
              <use href="#bad" x="40"/>
              <image x="60" width="10" height="10" href="data:image/png;base64,AAAA"/>
            </svg>
            """
        for _ in 0..<2 {
            let report = SVG.DiagnosticCounts()
            _ = try SVG(parsingXML: xml, limits: .untrusted, diagnostics: report.record)
            #expect(report.counts == [.missingContent: 1])
        }
    }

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
