// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
import Foundation
import Testing
@testable import SwiftDrawDiffCore

struct RegionReportTests {

    private static let manifest = """
        {
          "chart/edge": {
            "size": [100, 100],
            "checks": [
              {"label": "Bar", "rect": [0, 0, 100, 75], "color": "#278329", "tolerance": 3, "coverage": [99, 100]},
              {"label": "Arrowhead", "rect": [50, 80, 5, 5], "color": "#000000", "tolerance": 20, "coverage": [30, 80]}
            ]
          }
        }
        """

    private func emptyDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func directory(compare: Bool = false, scale: Int = 1) throws -> URL {
        let url = try emptyDirectory()
        let json = """
            {"scale": \(scale), "resvg": "test", "results": [{"name": "chart/edge"}]}
            """
        try Data(json.utf8).write(to: url.appendingPathComponent(compare ? "compare.json" : "scores.json"))
        return url
    }

    private func chart(scale: Int, arrow: Bool) -> Bitmap {
        let side = 100 * scale
        var bitmap = Bitmap.white(width: side, height: side)
        for row in 0..<(85 * scale) {
            for column in 0..<side {
                let offset = (row * side + column) * 4
                if row < 75 * scale {
                    bitmap.pixels.replaceSubrange(offset..<(offset + 3), with: [39, 128, 41])
                } else if arrow && row >= 80 * scale && (50 * scale..<(53 * scale)).contains(column) {
                    bitmap.pixels.replaceSubrange(offset..<(offset + 3), with: [20, 10, 0])
                }
            }
        }
        return bitmap
    }

    private func write(_ bitmap: Bitmap, renderer: String, to directory: URL) throws {
        let folder = directory.appendingPathComponent("\(renderer)/chart")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bitmap.writePNG(to: folder.appendingPathComponent("edge.png"))
    }

    @Test(arguments: [1, 2, 3], [true, false])
    func standaloneChecksMeasureOnlyTheSuppliedPNGs(scale: Int, arrow: Bool) throws {
        let dir = try emptyDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let manifest = dir.appendingPathComponent("regions.json")
        try Data(Self.manifest.utf8).write(to: manifest)
        try write(chart(scale: scale, arrow: arrow), renderer: "captures", to: dir)
        let folder = dir.appendingPathComponent("captures")
        let image = folder.appendingPathComponent("chart/edge.png")
        let original = try Data(contentsOf: image)
        let report = try RegionReport(manifest: Data(Self.manifest.utf8), pngDirectory: folder, scale: scale)
        #expect(report.scale == scale)
        #expect(report.candidate == "png")
        #expect(report.results.map(\.file) == ["chart/edge"])
        #expect(report.results.first?.measurements.map(\.passed) == [true, arrow])

        let status = try checkPNGs(manifest: manifest, directory: folder, scale: scale)
        #expect(status == (arrow ? 0 : 1))
        let measurements = try Data(contentsOf: folder.appendingPathComponent("checks.json"))
        #expect(try JSONEncoder.report.encode(report) == measurements)
        #expect(try Data(contentsOf: image) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["chart", "checks.json"])
    }

    @Test(arguments: ["missing", "wrongSize", "symlink", "invalidPNG", "renamedGIF"])
    func standaloneChecksRejectUnavailableImages(_ issue: String) throws {
        let dir = try emptyDirectory()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("captures")
        try fm.createDirectory(at: folder.appendingPathComponent("chart"), withIntermediateDirectories: true)
        let image = folder.appendingPathComponent("chart/edge.png")
        switch issue {
        case "wrongSize":
            try Bitmap.white(width: 99, height: 100).writePNG(to: image)
        case "symlink":
            try write(chart(scale: 1, arrow: true), renderer: "outside", to: dir)
            try fm.createSymbolicLink(
                at: image,
                withDestinationURL: dir.appendingPathComponent("outside/chart/edge.png")
            )
        case "invalidPNG":
            try Data("invalid".utf8).write(to: image)
        case "renamedGIF":
            let gif = try #require(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAkQBADs="))
            try gif.write(to: image)
            #expect(Bitmap.size(of: image)?.width == 1)
        default: break
        }
        let report = try RegionReport(manifest: Data(Self.manifest.utf8), pngDirectory: folder, scale: 1)
        let result = try #require(report.results.first)
        #expect(!result.passed)
        #expect(result.measurements.isEmpty)
        let error = try #require(result.error)
        #expect(error.contains(issue == "wrongSize" ? "99×100" : "Missing or unreadable image"))
        let manifest = dir.appendingPathComponent("regions.json")
        try Data(Self.manifest.utf8).write(to: manifest)
        #expect(try checkPNGs(manifest: manifest, directory: folder, scale: 1) == 1)
    }

    @Test(arguments: ["scores.json", "compare.json", "pdf-scores.json", "checks.json"])
    func standaloneChecksProtectExistingReports(_ filename: String) throws {
        let dir = try emptyDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let manifest = dir.appendingPathComponent("regions.json")
        try Data(Self.manifest.utf8).write(to: manifest)
        let protected = dir.appendingPathComponent(filename)
        let original = Data("existing report".utf8)
        try original.write(to: protected)
        #expect(throws: Options.Error.self) {
            try checkPNGs(manifest: manifest, directory: dir, scale: 1)
        }
        #expect(try Data(contentsOf: protected) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 2)
    }

    @Test
    func standaloneChecksValidateManifestPathsAndScale() throws {
        let dir = try emptyDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let escaped = Self.manifest.replacingOccurrences(of: "chart/edge", with: "../escape")
        #expect(throws: Options.Error.self) {
            try RegionReport(manifest: Data(escaped.utf8), pngDirectory: dir, scale: 1)
        }
        #expect(throws: Options.Error.self) {
            try RegionReport(manifest: Data(Self.manifest.utf8), pngDirectory: dir, scale: 0)
        }
    }

    @Test(arguments: [1, 2, 3])
    func missingArrowWithSmallAggregateDifference(scale: Int) throws {
        let dir = try directory(scale: scale)
        defer { try? FileManager.default.removeItem(at: dir) }
        let complete = chart(scale: scale, arrow: true)
        let missing = chart(scale: scale, arrow: false)
        let aggregate = try #require(Diff.compare(complete, missing, blur: 0))
        #expect(aggregate.score < 0.01)
        try write(complete, renderer: "webkit", to: dir)
        try write(missing, renderer: "swiftdraw", to: dir)
        try write(missing, renderer: "resvg", to: dir)

        let report = try RegionReport(manifest: Data(Self.manifest.utf8), directory: dir)
        #expect(report.candidate == "swiftdraw")
        #expect(report.results.map(\.passed) == [false, true, false])
        #expect(report.results[0].measurements.map(\.passed) == [true, false])
        #expect(report.results[1].measurements.map(\.coverage) == [100, 60])
    }

    @Test
    func measuresBothRevisionsAndFlagsMissingOrMissizedImages() throws {
        let dir = try directory(compare: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(chart(scale: 1, arrow: true), renderer: "head", to: dir)
        try write(chart(scale: 1, arrow: false), renderer: "base", to: dir)
        try write(.white(width: 50, height: 100), renderer: "webkit", to: dir)
        let report = try RegionReport(manifest: Data(Self.manifest.utf8), directory: dir)
        #expect(report.candidate == "head")
        #expect(report.results.map(\.renderer) == ["head", "base", "webkit", "resvg"])
        #expect(report.results.map(\.passed) == [true, false, false, false])
        #expect(report.results[2].error?.contains("50×100") == true)
        #expect(report.results[3].error != nil)
        let manifest = dir.appendingPathComponent("regions.json")
        try Data(Self.manifest.utf8).write(to: manifest)
        #expect(try checkRegions(manifest: manifest, directory: dir) == 0)
    }

    @Test(arguments: ["direct", "pdf"])
    func bothNativePathsAreRequiredForPDFReplay(_ renderer: String) throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.moveItem(
            at: dir.appendingPathComponent("scores.json"),
            to: dir.appendingPathComponent("pdf-scores.json")
        )
        let manifest = dir.appendingPathComponent("regions.json")
        try Data(Self.manifest.utf8).write(to: manifest)
        let complete = chart(scale: 1, arrow: true)
        try write(complete, renderer: renderer == "direct" ? "pdf" : "direct", to: dir)
        #expect(try checkRegions(manifest: manifest, directory: dir) == 1)
        try write(chart(scale: 1, arrow: false), renderer: renderer, to: dir)
        #expect(try checkRegions(manifest: manifest, directory: dir) == 1)
        try write(complete, renderer: renderer, to: dir)
        #expect(try checkRegions(manifest: manifest, directory: dir) == 0)
    }

    @Test
    func blackBackgroundDistinguishesWhiteMarksFromTransparentPixels() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("swiftdraw/chart")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let png = try BitmapTests.png(
            width: 3,
            height: 1,
            rgba: [255, 255, 255, 0, 255, 255, 255, 255, 120, 240, 60, 128],
            colorSpace: Bitmap.sRGB
        )
        try png.write(to: folder.appendingPathComponent("edge.png"))
        let manifest = """
            {"chart/edge": {"size":[3,1],"checks":[
              {"label":"Default","rect":[0,0,2,1],"color":"#ffffff","tolerance":0,"coverage":[100,100]},
              {"label":"White","rect":[0,0,2,1],"matte":"black","color":"#ffffff","tolerance":0,"coverage":[50,50]},
              {"label":"Half","rect":[2,0,1,1],"matte":"black","color":"#3c781e","tolerance":1,"coverage":[100,100]}
            ]}}
            """
        let report = try RegionReport(manifest: Data(manifest.utf8), directory: dir)
        #expect(report.results[0].passed)
        #expect(report.results[0].measurements.map(\.coverage) == [100, 50, 100])
        let standalone = try RegionReport(
            manifest: Data(manifest.utf8),
            pngDirectory: dir.appendingPathComponent("swiftdraw"),
            scale: 1
        )
        #expect(standalone.results.first?.measurements.map(\.coverage) == [100, 50, 100])
        let black = try Bitmap(imageData: png, matte: .black).fitted(width: 4, height: 2, matte: .black)
        for i in stride(from: 12, to: black.pixels.count, by: 4) {
            #expect(Array(black.pixels[i..<(i + 4)]) == [0, 0, 0, 255])
        }
        let unknown = manifest.replacingOccurrences(of: "black", with: "grey")
        #expect(throws: DecodingError.self) {
            try RegionReport(manifest: Data(unknown.utf8), directory: dir)
        }
    }

    @Test
    func onlyResvgCanRoundOnePixelShort() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let short = chart(scale: 1, arrow: true).fitted(width: 99, height: 100)
        try write(short, renderer: "swiftdraw", to: dir)
        try write(short, renderer: "resvg", to: dir)
        let report = try RegionReport(manifest: Data(Self.manifest.utf8), directory: dir)
        #expect(report.results[0].error?.contains("99×100") == true)
        #expect(report.results[2].passed)
    }

    @Test
    func recordsResvgRoundingAtTripleScale() throws {
        let dir = try directory(scale: 3)
        defer { try? FileManager.default.removeItem(at: dir) }
        let chart = chart(scale: 3, arrow: true)
        try write(chart.fitted(width: 298, height: 300), renderer: "resvg", to: dir)
        try write(chart.fitted(width: 298, height: 300), renderer: "swiftdraw", to: dir)
        let report = try RegionReport(manifest: Data(Self.manifest.utf8), directory: dir)
        #expect(report.results[0].error?.contains("298×300") == true)
        #expect(report.results[2].originalPixels == [298, 300])
        #expect(report.results[2].passed)
        try write(chart.fitted(width: 297, height: 300), renderer: "resvg", to: dir)
        let mismatch = try RegionReport(manifest: Data(Self.manifest.utf8), directory: dir)
        #expect(mismatch.results[2].error?.contains("297×300") == true)
    }

    @Test(arguments: [
        ("chart/edge", "../escape"), ("chart/edge", "missing"), ("Arrowhead", "Bar"), ("#000000", "black"),
        ("50, 80, 5, 5", "50, 80, 5, 21"), ("50, 80, 5, 5", "50, 80, 0"), ("30, 80", "80, 30"),
        ("30, 80", "0, 100"), ("20,", "255,"), ("100, 100", "99999, 100"),
    ])
    func invalidExpectations(from: String, to: String) throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let manifest = Self.manifest.replacingOccurrences(of: from, with: to)
        #expect(throws: Options.Error.self) {
            try RegionReport(manifest: Data(manifest.utf8), directory: dir)
        }
    }

    @Test
    func requiresExplicitChecks() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(throws: Options.Error.self) {
            try RegionReport(manifest: Data("{}".utf8), directory: dir)
        }
    }
}
