// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import Testing
@testable import SwiftDraw

struct CGCompositingTests {
    private func pixel(_ svg: SVG, _ x: Int, _ y: Int, pdf: Bool = false) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        if pdf {
            let data = try svg.pdfData(limits: .untrusted)
            let provider = try #require(CGDataProvider(data: data as CFData))
            let document = try #require(CGPDFDocument(provider))
            let page = try #require(document.page(at: 1))
            context.translateBy(x: -CGFloat(x), y: 1 + CGFloat(y) - svg.size.height)
            context.drawPDFPage(page)
        } else {
            context.translateBy(x: -CGFloat(x), y: 1 + CGFloat(y))
            context.scaleBy(x: 1, y: -1)
            CGRenderer(context: context).perform(svg.commands)
        }
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 4))
    }

    private func expectColor(
        _ value: [UInt8],
        _ target: [Int],
        tolerance: Int = 1,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(value.count == target.count, sourceLocation: sourceLocation)
        #expect(
            zip(value, target).allSatisfy { abs(Int($0) - $1) <= tolerance },
            "Expected \(target), got \(value)",
            sourceLocation: sourceLocation
        )
    }

    @Test(arguments: [false, true])
    func cssBackgroundFillsViewportBeforeArtwork(pdf: Bool) throws {
        let xml = """
            <svg width="100" height="60" viewBox="-5 -5 10 10" style="background:red">
              <style>svg { background-color: #0000ff80 !important }</style>
              <rect x="-5" y="-5" width="5" height="10" fill="lime"/>
            </svg>
            """
        let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
        try expectColor(pixel(svg, 1, 5, pdf: pdf), [0, 0, 128, 128])
        try expectColor(pixel(svg, 98, 50, pdf: pdf), [0, 0, 128, 128])
        try expectColor(pixel(svg, 35, 25, pdf: pdf), [0, 255, 0, 255])
        try expectColor(pixel(svg, 65, 25, pdf: pdf), [0, 0, 128, 128])
    }

    @Test
    func backgroundIsCSSOnlyAndResolvesCurrentColor() throws {
        let markup = [
            ("background-color='red'", [0, 0, 0, 0]),
            ("style='background:#00f;background-color:transparent'", [0, 0, 0, 0]),
            ("style='background-color:blue;background:currentColor;color:lime'", [0, 255, 0, 255]),
            ("style='background-color:red;background-color:invalid'", [255, 0, 0, 255]),
            ("style='background-color:red;display:none'", [0, 0, 0, 0]),
        ]
        for (attribute, expected) in markup {
            let xml = "<svg width='10' height='10' \(attribute)><g style='background:blue'/></svg>"
            let svg = try SVG(parsing: Data(xml.utf8), limits: .untrusted)
            try expectColor(pixel(svg, 3, 3), expected)
        }
    }

    private let backdrop = "<rect width='60' height='40' fill='#ffc000'/>"
    private let sky = "<rect width='40' height='40' fill='#00a0ff'/>"

    private func painting(_ body: String) throws -> SVG {
        let xml = "<svg width='60' height='40'>\(backdrop)\(body)</svg>"
        return try SVG(parsing: Data(xml.utf8), limits: .untrusted)
    }

    @Test(arguments: [false, true])
    func blendsOnlyAfterPaintingTheWholeGroup(pdf: Bool) throws {
        let svg = try painting(
            """
            <g style="mix-blend-mode:multiply" opacity="0.5">
              \(sky)
              <rect x="20" width="20" height="40" fill="#ff00ff"/>
            </g>
            <rect x="50" width="10" height="40" fill="#00a0ff"/>
            """
        )
        try expectColor(pixel(svg, 10, 20, pdf: pdf), [128, 156, 0, 255], tolerance: 2)
        try expectColor(pixel(svg, 30, 20, pdf: pdf), [255, 96, 0, 255])
        try expectColor(pixel(svg, 45, 20, pdf: pdf), [255, 192, 0, 255])
        try expectColor(pixel(svg, 55, 20, pdf: pdf), [0, 160, 255, 255])
    }

    @Test(arguments: [false, true])
    func isolationAndExplicitNormalAreRespected(pdf: Bool) throws {
        for (wrapper, expected) in [
            ("", [0, 120, 0, 255]),
            ("transform='translate(1 1)'", [0, 120, 0, 255]),
            ("style='isolation:isolate'", [0, 160, 255, 255]),
        ] {
            let svg = try painting(
                """
                <style>.mixed { mix-blend-mode: multiply !important }</style>
                <g \(wrapper)><g class="mixed" style="mix-blend-mode:normal">\(sky)</g></g>
                """
            )
            try expectColor(pixel(svg, 10, 20, pdf: pdf), expected)
        }
        let normal = try painting(
            """
            <g mix-blend-mode="multiply">\(sky)</g>
            <g style="mix-blend-mode:multiply;mix-blend-mode:normal">\(sky)</g>
            """
        )
        try expectColor(pixel(normal, 16, 20, pdf: pdf), [0, 160, 255, 255])
    }

    @Test(arguments: [false, true])
    func embeddedDocumentBlendsInsideItsImage(pdf: Bool) throws {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="40" height="40">
              <g style="mix-blend-mode:multiply">\(sky)</g>
            </svg>
            """
        let url = "data:image/svg+xml;base64,\(Data(xml.utf8).base64EncodedString())"
        for (attributes, expected) in [
            ("", [0, 160, 255, 255]),
            ("overflow='visible'", [0, 160, 255, 255]),
            ("style='mix-blend-mode:multiply'", [0, 120, 0, 255]),
        ] {
            let svg = try painting("<image x='5' width='40' height='40' href='\(url)' \(attributes)/>")
            try expectColor(pixel(svg, 14, 20, pdf: pdf), expected)
            try expectColor(pixel(svg, 50, 20, pdf: pdf), [255, 192, 0, 255])
        }
    }

    @Test(arguments: [false, true])
    func embeddedDocumentUsesItsOwnBackdropForColorDodge(pdf: Bool) throws {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="40" height="40">
              <rect width="40" height="40" fill="#008040"/>
              <rect width="20" height="40" style="mix-blend-mode:color-dodge" fill="white" opacity=".25"/>
            </svg>
            """
        let url = "data:image/svg+xml;base64,\(Data(xml.utf8).base64EncodedString())"
        let filter = """
            <filter id="f" filterUnits="userSpaceOnUse" x="0" y="0" width="60" height="40">
              <feImage x="5" y="0" width="40" height="40" href="\(url)"/>
            </filter>
            <rect width="60" height="40" filter="url(#f)"/>
            """
        for image in ["<image x='5' width='40' height='40' href='\(url)'/>", filter] {
            let svg = try painting(image)
            try expectColor(pixel(svg, 14, 20, pdf: pdf), [0, 160, 112, 255], tolerance: 2)
            try expectColor(pixel(svg, 36, 20, pdf: pdf), [0, 128, 64, 255], tolerance: 2)
            try expectColor(pixel(svg, 50, 20, pdf: pdf), [255, 192, 0, 255])
        }
    }

    @Test(arguments: [false, true])
    func artisticBlendClampsBeforeApplyingCoverage(pdf: Bool) throws {
        // In all three cases the colors below are obtained by first blending straight
        // channels, then applying source coverage to that result (Compositing 1 §10).
        for (mode, paint, expected) in [
            ("color-dodge", "white", [0, 160, 112, 255]),
            ("color-burn", "black", [0, 96, 48, 255]),
            ("plus-lighter", "#c86432", [50, 153, 77, 255]),
        ] {
            for alpha in ["opacity='.25'", "fill-opacity='.25'"] {
                let svg = try painting(
                    """
                    <rect width="60" height="40" fill="#008040"/>
                    <g transform="translate(10 0)">
                        <rect width="30" height="40" style="mix-blend-mode:\(mode)" fill="\(paint)" \(alpha)/>
                    </g>
                    <rect x="50" width="10" height="40" fill="red"/>
                    """
                )
                try expectColor(pixel(svg, 5, 12, pdf: pdf), [0, 128, 64, 255], tolerance: 2)
                try expectColor(pixel(svg, 25, 12, pdf: pdf), expected, tolerance: 2)
                try expectColor(pixel(svg, 55, 12, pdf: pdf), [255, 0, 0, 255])
                // Retain later shapes as vector paint after the bounded composition.
                let end = try #require(svg.commands.lastIndex { if case .popFilterLayer = $0 { true } else { false } })
                #expect(svg.commands.dropFirst(end + 1).contains { if case .fill = $0 { true } else { false } })
            }
        }
    }

    @Test(arguments: [false, true])
    func colorDodgeUsesOnlyItsOwnIsolatedBackdrop(pdf: Bool) throws {
        let svg = try painting(
            """
            <g style="isolation:isolate" transform="translate(5 0)">
                <rect width="15" height="40" fill="#008040"/>
                <rect width="30" height="40" fill="white" fill-opacity=".25" style="mix-blend-mode:color-dodge"/>
            </g>
            """
        )
        try expectColor(pixel(svg, 10, 12, pdf: pdf), [0, 160, 112, 255], tolerance: 2)
        try expectColor(pixel(svg, 26, 12, pdf: pdf), [255, 208, 64, 255], tolerance: 2)
    }

    @Test
    func manyArtisticBlendsRespectTheNestingAllowance() throws {
        var policy = SVG.Limits.untrusted
        policy.maxRecursiveDepth = 2
        let row = "<rect width='10' height='10' fill='white' style='mix-blend-mode:color-dodge'/>"
        let xml = "<svg width='60' height='40'>\(backdrop)\(String(repeating: row, count: 6))</svg>"
        #expect(throws: SVG.LimitError(resource: .recursiveDepth, limit: 2)) {
            _ = try SVG(parsing: Data(xml.utf8), limits: policy)
        }
        let open = "<g style='mix-blend-mode:color-burn'>" + backdrop
        let body = String(repeating: open, count: 6) + row + String(repeating: "</g>", count: 6)
        let nested = "<svg width='60' height='40'>\(body)</svg>"
        #expect(throws: SVG.LimitError(resource: .recursiveDepth, limit: 2)) {
            _ = try SVG(parsing: Data(nested.utf8), limits: policy)
        }
    }

    @Test(arguments: [1, 2])
    func manyTransparencyGroupsSurviveVectorReplay(paints: Int) throws {
        let cells = (0..<60).map { x in
            let rect = "<rect x='\(x)' width='1' height='40' fill='blue'/>"
            return "<g opacity='.5'>\(String(repeating: rect, count: paints))</g>"
        }
        let svg = try painting(cells.joined())
        let groups = svg.commands.count { if case .pushTransparencyLayer = $0 { return true } else { return false } }
        #expect(groups == (paints == 1 ? 0 : 60))
        for x in [0, 24, 59] {
            try expectColor(pixel(svg, x, 13, pdf: true), [128, 96, 128, 255], tolerance: 2)
        }
        #if canImport(zlib)
        let original = try svg.pdfData(limits: .untrusted)
        var secondPass = original
        try QuartzPDFGroups.preserveRGB(in: &secondPass)
        #expect(secondPass == original)
        #endif
    }

    #if canImport(zlib)
    @Test
    func pdfNormalizerLeavesUnrecognizedStructuresAlone() throws {
        let token = "/Group << /S /Transparency /CS 10 0 R /I true /K false >>"
        for suffix in ["", "999999999999", "7"] {
            let original = Data("%PDF-1.3\nxref\n0 9999999999\n\(token)\nstartxref\n\(suffix)\n%%EOF".utf8)
            var candidate = original
            try QuartzPDFGroups.preserveRGB(in: &candidate)
            #expect(candidate == original)
        }
    }
    #endif

    @Test
    func generatedSingleFillRestoresAlphaBeforeItsSibling() throws {
        let xml = """
            <svg width="60" height="40">
              <rect width="11.5" height="40" fill="blue" opacity=".5"/>
              <rect x="20" width="40" height="40" fill="red"/>
            </svg>
            """
        let code = try CGTextRenderer.render(data: Data(xml.utf8), options: .default, api: .uiKit, precision: 2)
        let alpha = try #require(code.range(of: "ctx.setAlpha(0.5)"))
        let first = try #require(code.range(of: "ctx.fill("))
        let restore = try #require(code[first.upperBound...].range(of: "ctx.restoreGState()"))
        let last = try #require(code.range(of: "ctx.fill(", options: .backwards))
        #expect(alpha.upperBound < first.lowerBound)
        #expect(restore.upperBound < last.lowerBound)
        #expect(!code.contains("beginTransparencyLayer"))
        #expect(!code.contains("endTransparencyLayer"))
    }

    @Test
    func blendingObeysSurfaceLimitsAndSwiftCodeGeneration() throws {
        let group = "<g style='mix-blend-mode:color-burn'>\(sky)</g>"
        let xml = "<svg width='60' height='40'>\(backdrop)\(group)</svg>"
        let code = try CGTextRenderer.render(data: Data(xml.utf8), options: .default, api: .uiKit, precision: 2)
        let blend = try #require(code.range(of: "ctx.setBlendMode(.colorBurn)"))
        let begin = try #require(code.range(of: "ctx.beginTransparencyLayer("))
        let end = try #require(code.range(of: "ctx.endTransparencyLayer()"))
        #expect(blend.lowerBound < begin.lowerBound)
        #expect(begin.upperBound < end.lowerBound)

        let svg = try painting(group)
        var policy = SVG.Limits.untrusted
        policy.maxSurfacePixels = 0
        #expect(throws: SVG.LimitError(resource: .surfacePixels, limit: 0)) {
            _ = try svg.pdfData(limits: policy)
        }
    }
}
#endif
