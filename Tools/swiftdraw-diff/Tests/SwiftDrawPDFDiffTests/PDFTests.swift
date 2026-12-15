// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import CoreGraphics
import Foundation
import SwiftDraw
import SwiftDrawDiffCore
import Testing
@testable import swiftdraw_pdf_diff

struct PDFTests {
    private let svg = Data(
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="32.25" height="18">
          <rect width="32.25" height="7" fill="#e32341"/>
          <rect y="9" width="32.25" height="9" fill="#005023" fill-opacity=".6"/>
        </svg>
        """.utf8
    )

    @Test
    func reducingFilterResolutionRequiresAnExplicitFactor() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = directory.appendingPathComponent("sample.svg")
        try svg.write(to: fixture)
        let command = ["--out", directory.appendingPathComponent("reports").path, fixture.path]
        let normal = try PDFCommand(arguments: command)
        #expect(normal.filterDownsampling == 1)
        let option = ["--filter-downsampling", "4"]
        let reader = try PDFCommand(arguments: command + option)
        #expect(reader.filterDownsampling == 4)
        let drawing = try NativeDrawing(data: svg, scale: 2, filterDownsampling: reader.filterDownsampling)
        #expect(drawing.limits.maxFilterDownsamplingFactor == 4)
        #expect(drawing.limits.maxFilterWork == SVG.Limits.untrusted.maxFilterWork)
        for extra in [
            option + option, ["--filter-downsampling"], ["--filter-downsampling", "0"],
            ["--filter-downsampling", "1.2"],
        ] {
            #expect(throws: Options.Error.self) { try PDFCommand(arguments: command + extra) }
        }
    }

    @Test(arguments: [1, 2, 3])
    func orientationAndOpacity(scale: Int) throws {
        let drawing = try NativeDrawing(data: svg, scale: scale, viewport: PointSize(width: 32, height: 18))
        #expect(drawing.pageSize == CGSize(width: 64.5, height: 36))
        #expect(drawing.pixels == PointSize(width: 32 * scale, height: 18 * scale))
        let direct = try drawing.direct()
        let replay = try drawing.replay(drawing.export())
        #expect(direct.rgba[0..<4] == [227, 35, 65, 255])
        #expect(direct.rgba.last == 153)
        #expect(replay.rgba[0..<4] == [227, 35, 65, 255])
        #expect(replay.rgba.last == 153)
        #expect(!drawing.incomplete)
    }

    @Test
    func unresolvedViewportAndExternalImageDiagnosticsRemainVisible() throws {
        let data = Data(#"<svg><image href="other.png" width="35" height="15"/></svg>"#.utf8)
        let drawing = try NativeDrawing(data: data, scale: 2)
        #expect(drawing.pixels == PointSize(width: 600, height: 300))
        #expect(drawing.incomplete)
    }

    @Test
    func detectsLostWhiteShapes() throws {
        let size = PointSize(width: 8, height: 8)
        let clear = try Raster(size: size) { _ in }
        let white = try Raster(size: size) { context in
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        #expect(clear.transparent)
        #expect(!white.transparent)
        #expect(clear.composite(overBlack: false) == white.composite(overBlack: false))
        let difference = try #require(
            Diff.compare(clear.composite(overBlack: true), white.composite(overBlack: true), blur: 1)
        )
        #expect(difference.score == 1)
    }

    @Test
    func capsVeryLargeViewportsAndRejectsInvalidSizes() throws {
        let data = Data(#"<svg width="12000" height="12000"><circle r="2"/></svg>"#.utf8)
        let drawing = try NativeDrawing(data: data, scale: 3)
        #expect(drawing.pageSize == CGSize(width: 2048, height: 2048))
        #expect(drawing.pixels == PointSize(width: 2048, height: 2048))
        #expect(throws: Options.Error.self) {
            try Raster(size: PointSize(width: 2400, height: 2400)) { _ in }
        }
        #expect(throws: Options.Error.self) {
            try Raster(size: PointSize(width: 0, height: 1)) { _ in }
        }
        #expect(throws: Options.Error.self) {
            try Raster(size: PointSize(width: 2401, height: 1)) { _ in }
        }
    }

    @Test(arguments: [true, false])
    func roundedAutomaticSizesStayInsideTheAreaLimit(landscape: Bool) throws {
        let w = landscape ? 1050 : 1000
        let h = landscape ? 1000 : 1050
        let xml = #"<svg width="\#(w)" height="\#(h)"><rect width="10" height="9"/></svg>"#
        let drawing = try NativeDrawing(data: Data(xml.utf8), scale: 3)
        #expect(drawing.pixels.width == (landscape ? 2099 : 1998))
        #expect(drawing.pixels.height == (landscape ? 1998 : 2099))
        #expect(drawing.pixels.width * drawing.pixels.height <= 4_194_304)
    }

    @Test
    func explicitSamplingDimensionsCannotBeResizedToFit() throws {
        let viewport = PointSize(width: 1024, height: 706)
        let drawing = try NativeDrawing(data: svg, scale: 3, viewport: viewport)
        #expect(drawing.pixels == PointSize(width: 3072, height: 2118))
        #expect(throws: Options.Error.self) { try drawing.direct() }
    }

    @Test
    func microscopicArtworkKeepsItsSizeAndCanBeMagnified() throws {
        let data = Data(
            """
            <svg width="0.0000002" height="0.0000001" viewBox="0 0 80 40">
              <rect width="40" height="20" fill="red"/>
              <rect x="40" y="20" width="40" height="20" fill="blue"/>
            </svg>
            """.utf8
        )
        let automatic = try NativeDrawing(data: data, scale: 3)
        #expect(automatic.pixels == PointSize(width: 1, height: 1))
        let viewport = PointSize(width: 160, height: 80)
        let drawing = try NativeDrawing(data: data, scale: 1, viewport: viewport)
        #expect(abs(drawing.svg.size.width - 2e-7) < 1e-13)
        #expect(abs(drawing.svg.size.height - 1e-7) < 1e-13)
        #expect(abs(drawing.pageSize.width - 32) < 0.000001)
        #expect(abs(drawing.pageSize.height - 16) < 0.000001)
        for image in [try drawing.direct(), try drawing.replay(drawing.export())] {
            let red = (20 * 160 + 20) * 4
            let blue = (60 * 160 + 140) * 4
            #expect(image.rgba[red..<(red + 4)] == [255, 0, 0, 255])
            #expect(image.rgba[blue..<(blue + 4)] == [0, 0, 255, 255])
            #expect(image.rgba[(20 * 160 + 140) * 4 + 3] == 0)
        }
    }

    @Test(arguments: [1, 2, 3])
    func adjacentCrispCellsShareAnOpaqueEdgeAtEveryScale(scale: Int) throws {
        let data = Data(
            """
            <svg width="24" height="8" shape-rendering="crispEdges">
              <rect width="24" height="8" fill="red"/>
              <rect width="11.25" height="8" fill="lime"/>
              <rect x="11.25" width="12.75" height="8" fill="lime"/>
            </svg>
            """.utf8
        )
        let drawing = try NativeDrawing(data: data, scale: scale)
        for raster in [try drawing.direct(), try drawing.replay(drawing.export())] {
            let expected: [UInt8] = [0, 255, 0, 255]
            #expect(
                stride(from: 0, to: raster.rgba.count, by: 4).allSatisfy { i in
                    raster.rgba[i..<(i + 4)].elementsEqual(expected)
                }
            )
        }
    }

    @Test
    func mixedPageKeepsTheSecondShapesSmoothEdgeInBothOutputs() throws {
        let data = Data(
            """
            <svg width="24" height="8">
              <rect shape-rendering="crispEdges" width="8.25" height="8"/>
              <rect x="12" width="8.25" height="8"/>
            </svg>
            """.utf8
        )
        let drawing = try NativeDrawing(data: data, scale: 1)
        let direct = try drawing.direct()
        let replay = try drawing.replay(drawing.export())
        let first = 8 * 4 + 3
        let second = 20 * 4 + 3
        // Quartz and WebKit include the last touched pixel of a crisp rectangle.
        #expect(direct.rgba[first] == 255)
        #expect(direct.rgba[first + 4] == 0)
        #expect((1...254).contains(direct.rgba[second]))
        #expect((1...254).contains(replay.rgba[second]))
    }

    @Test
    func refusesAnUnrepresentablePageAspectRatio() {
        let data = Data(#"<svg width="12000" height="0.000000001"><rect width="1" height="1"/></svg>"#.utf8)
        #expect(throws: Options.Error.self) { try NativeDrawing(data: data, scale: 2) }
    }

    @Test
    func producesSemanticResultsAndKeepsPriorOutput() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("run")
        let manifest = directory.appendingPathComponent("regions.json")
        try svg.write(to: directory.appendingPathComponent("label.svg"))
        let data = Data(
            """
            {"label":{"size":[32,18],"checks":[
              {"label":"Red","rect":[0,0,31,6],"color":"#e32341","tolerance":2,"coverage":[99,100]},
              {"label":"Absent label","rect":[0,9,31,8],"color":"#000000","tolerance":8,"coverage":[8,100]}
            ]}}
            """.utf8
        )
        try data.write(to: manifest)
        let command = try PDFCommand(arguments: ["--out", output.path, "--regions", manifest.path, directory.path])
        #expect(try command.run() == 1)
        let checks = try RegionReport(manifest: data, directory: output)
        #expect(checks.candidate == "pdf")
        #expect(checks.results.map(\.renderer) == ["pdf", "direct"])
        #expect(checks.results.map { $0.measurements.map(\.passed) } == [[true, false], [true, false]])
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("checks.json").path))
        let saved = output.appendingPathComponent("pages/label.pdf")
        let before = try Data(contentsOf: saved)
        #expect(throws: (any Error).self) { try command.run() }
        #expect(try Data(contentsOf: saved) == before)
    }

    @Test
    func matchingTransparentOutputsStillNeedReview() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("clipped.svg")
        let output = directory.appendingPathComponent("run")
        try Data(
            """
            <svg width="20" height="12" xmlns="http://www.w3.org/2000/svg">
              <path transform="translate(40)" d="M0 0H10V12H0Z"/>
            </svg>
            """.utf8
        ).write(to: file)
        let command = try PDFCommand(arguments: ["--out", output.path, file.path])
        #expect(try command.run() == 1)
        let bytes = try Data(contentsOf: output.appendingPathComponent("pdf-scores.json"))
        let report = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let entries = try #require(report["results"] as? [[String: Any]])
        let entry = try #require(entries.first)
        #expect(entry["error"] == nil)
        #expect(entry["directTransparent"] as? Bool == true)
        #expect(entry["pdfTransparent"] as? Bool == true)
        #expect(entry["white"] as? Double == 0)
        #expect(entry["black"] as? Double == 0)
    }

    @Test
    func eitherEmptySurfaceRequiresReviewRegardlessOfScore() {
        var entry = PDFReport.Entry(name: "white", missingContent: false, white: 0, black: 0)
        for direct in [true, false] {
            for replay in [true, false] {
                entry.directTransparent = direct
                entry.pdfTransparent = replay
                #expect(entry.needsReview(match: 1) == (direct || replay))
            }
        }
    }

    @Test
    func parseFailuresDoNotStopOtherFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("<svg>".utf8).write(to: directory.appendingPathComponent("bad.svg"))
        try svg.write(to: directory.appendingPathComponent("good.svg"))
        var options = Options()
        options.inputs = [directory]
        var report = PDFReport(scale: 1, match: 1)
        for input in options.svgFiles() { report.append(input, viewport: nil, output: directory) }
        #expect(report.results.map(\.name) == ["bad", "good"])
        #expect(report.results.map { $0.needsReview(match: 1) } == [true, false])
        #expect(report.results[0].error != nil)
        #expect(report.results[1].error == nil)
    }
}
