// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import Testing

@testable import SwiftDrawDOM

struct ParserXMLByteScannerTests {

    @Test(
        arguments: [
            ("7", 7),
            ("-7", -7),
            ("+.5", 0.5),
            ("5.", 5),
            ("-0", -0.0),
            ("12.5e1", 125),
            ("125E-2", 1.25),
            ("1e+2", 100),
            ("00012", 12),
            ("16777217", 16_777_217),
            ("0.1", 0.1),
            // more digits than a significand holds, and more than one exact step can scale
            ("3.14159265358979323846264338327950288", 3.141_592_653_589_793),
            ("1234567890123456789012345678", 1.234_567_890_123_456_8e27),
            ("0.0000000000000000000000000000012345", 1.234_5e-30),
            ("12345678901234567890e-25", 1.234_567_890_123_456_8e-6),
            ("1e-400", 0),
        ] as [(String, Double)]
    )
    func readsTheNumberGrammar(text: String, expected: Double) throws {
        let scanner = XMLParser.ByteScanner(string: text)
        #expect(try scanner.scanCoordinate() == DOM.Coordinate(expected))
        #expect(scanner.isAtEnd)
    }

    @Test(arguments: ["", " ", ".", "-", "+-1", "e1", "inf", "nan", "1e39", "1e999999999999999999999"])
    func rejectsWhatIsNotAFiniteNumber(_ text: String) {
        let scanner = XMLParser.ByteScanner(string: text)
        #expect(throws: (any Error).self) { _ = try scanner.scanCoordinate() }
    }

    @Test(
        arguments: [
            ("1-2", [1, -2]),
            ("1.5.5", [1.5, 0.5]),
            ("1e2.5", [100, 0.5]),
            ("1+2", [1, 2]),
            (" \t\n\r\u{C}3 4", [3, 4]),
        ] as [(String, [DOM.Coordinate])]
    )
    func endsANumberWhereTheNextOneStarts(text: String, expected: [DOM.Coordinate]) throws {
        let scanner = XMLParser.ByteScanner(string: text)
        #expect(try expected.map { _ in try scanner.scanCoordinate() } == expected)
        #expect(scanner.isAtEnd)
    }

    @Test
    func arcFlagsNeedNoSeparator() throws {
        let segments = try XMLParser().parsePathSegments("M0 0a1 2 3 01.5-6")
        let arc = DOM.Path.Segment.arc(
            rx: 1,
            ry: 2,
            rotate: 3,
            large: false,
            sweep: true,
            x: 0.5,
            y: -6,
            space: .relative
        )
        #expect(segments.last == arc)
    }

    @Test
    func pathEndsAtACharacterOutsideItsGrammar() throws {
        #expect(try XMLParser().parsePathSegments("M1 2L3 4\u{A0}L5 6").count == 2)
        #expect(try XMLParser().parsePathSegments("M1 2L3 4é").count == 2)
    }

    // Each command searched the rest of its run, so 20,000 of them took 20 seconds.
    @Test(.timeLimit(.minutes(1)))
    func readsALongRunOfCommandsInLinearTime() throws {
        let closes = String(repeating: "Z", count: 200_000)
        #expect(try XMLParser().parsePathSegments("M0 0\(closes)").count == 200_001)
    }
}
