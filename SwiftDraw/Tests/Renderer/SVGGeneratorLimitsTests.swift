// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDraw
import Testing

struct SVGGeneratorLimitsTests {
    private static let artwork = Data(
        #"<svg width="24" height="24"><path d="M1 1L20 1L1 20Z"/></svg>"#.utf8
    )

    @Test
    func fileAndDataChargeTheSameSourceBytes() throws {
        let data = Self.artwork
        try Self.withFile(data) { url in
            var limits = SVG.Limits.default
            limits.maxInputBytes = data.count
            let code = try SVGExecution.run(limits: limits) {
                try CGTextRenderer.render(fileURL: url, options: [], api: .uiKit, precision: 3)
            }
            #expect(!code.isEmpty)
            limits.maxInputBytes -= 1
            let expected = SVG.LimitError(resource: .inputBytes, limit: data.count - 1)
            #expect(throws: expected) {
                try SVGExecution.run(limits: limits) {
                    try CGTextRenderer.render(fileURL: url, options: [], api: .uiKit, precision: 3)
                }
            }
            #expect(throws: expected) {
                try SVGExecution.run(limits: limits) {
                    try CGTextRenderer.render(data: data, options: [], api: .uiKit, precision: 3)
                }
            }
        }
    }

    @Test
    func pathSourceBytesCountBeforeParsing() {
        var limits = SVG.Limits.default
        limits.maxInputBytes = 3
        #expect(throws: SVG.LimitError(resource: .inputBytes, limit: 3)) {
            try SVGExecution.run(limits: limits) {
                try CGTextRenderer.renderPath(from: "M0 0L1 1")
            }
        }
    }

    @Test
    func allGeneratorEntryPointsApplyDefaultXMLDepthLimits() throws {
        let xml = String(repeating: "<svg>", count: 17) + String(repeating: "</svg>", count: 17)
        let data = Data(xml.utf8)
        let expected = SVG.LimitError(resource: .recursiveDepth, limit: SVG.Limits.default.maxRecursiveDepth)
        #expect(throws: expected) {
            try CGTextRenderer.render(data: data, options: [], api: .uiKit, precision: 3)
        }
        try Self.withFile(data) { url in
            #expect(throws: expected) {
                try CGTextRenderer.render(fileURL: url, options: [], api: .uiKit, precision: 3)
            }
            #expect(throws: expected) {
                try Self.symbols.render(regular: url, ultralight: nil, black: nil)
            }
        }
    }

    @Test
    func explicitSymbolVariantsRejectNonFileReferences() throws {
        let inline = try #require(URL(string: "data:image/svg+xml,%3Csvg/%3E"))
        try Self.withFile(Self.artwork) { url in
            #expect(throws: CocoaError.self) {
                try Self.symbols.render(regular: url, ultralight: inline, black: nil)
            }
        }
        #expect(throws: CocoaError.self) {
            try CGTextRenderer.render(fileURL: inline, options: [], api: .uiKit, precision: 3)
        }
    }

    @Test(arguments: [true, false])
    func nestedEvenOddSymbolContoursRespectDepthWithEitherOrder(outerFirst: Bool) throws {
        let limit = SVG.Limits.default.maxRecursiveDepth
        let contours = (0...limit).map { index in
            let width = 64 - 2 * index
            return "M\(index) \(index)h\(width)v\(width)h-\(width)Z"
        }
        let data = (outerFirst ? contours : Array(contours.reversed())).joined()
        let xml = #"<svg width="64" height="64"><path fill-rule="evenodd" d="\#(data)"/></svg>"#
        try Self.withFile(Data(xml.utf8)) { url in
            #expect(throws: SVG.LimitError(resource: .recursiveDepth, limit: limit)) {
                try Self.symbols.render(regular: url, ultralight: nil, black: nil)
            }
        }
    }

    private static var symbols: SFSymbolRenderer {
        SFSymbolRenderer(
            size: .small,
            options: [],
            insets: .init(),
            insetsUltralight: .init(),
            insetsBlack: .init(),
            precision: 3,
            isLegacyInsets: false
        )
    }

    private static func withFile(_ data: Data, _ body: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).svg")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }
}
