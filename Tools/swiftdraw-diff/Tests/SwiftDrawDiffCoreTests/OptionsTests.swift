// SwiftDraw fork change. Exercise comparison limits, color sensitivity and PNG checks.
import Foundation
import Testing
@testable import SwiftDrawDiffCore

struct OptionsTests {

    static func parse(_ args: [String]) throws -> Options {
        try Options.parse(args, fileExists: { !$0.hasPrefix("missing") })
    }

    @Test
    func defaults() throws {
        let o = try Self.parse(["Samples.bundle"])
        #expect(o.command == .report)
        #expect(o.inputs == [URL(fileURLWithPath: "Samples.bundle")])
        #expect(!o.usesResvg)
        #expect(o.scale == 2)
        #expect(o.jobs == ProcessInfo.processInfo.activeProcessorCount)
        #expect(o.match == 1)
        #expect(o.channelThreshold == 32)
        #expect(o.tolerance == 0.5)
        #expect(o.useCache)
    }

    @Test
    func limitsRendererConcurrency() throws {
        #expect(try Self.parse(["--jobs", "2", "a.svg"]).jobs == 2)
    }

    @Test(arguments: ["report", "compare"])
    func tighterReferenceChecksLeaveTheVerdictCutoffsUnchanged(_ command: String) throws {
        let options = try Self.parse([command, "--channel-threshold", "8", "panel.svg"])
        #expect(options.channelThreshold == 8)
        #expect(options.match == 1)
        #expect(options.tolerance == 0.5)
    }

    @Test(arguments: ["-1", "1.5", "33", "255", "nan", ""])
    func invalidChannelThresholds(_ invalid: String) {
        #expect(throws: Options.Error.self) {
            try Self.parse(["--channel-threshold", invalid, "panel.svg"])
        }
    }

    @Test
    func stricterReferenceChecksRevealThePaleDashboardPanel() throws {
        let canvas = Bitmap.white(width: 1, height: 1)
        let panel = Bitmap(width: 1, height: 1, pixels: [224, 244, 242, 255])
        let ordinary = try #require(Options().referenceDiff(canvas, panel))
        #expect(ordinary.ink == 1)
        #expect(ordinary.differing == 0)
        let strict = try Self.parse(["--channel-threshold", "8", "panel.svg"])
        let diff = try #require(strict.referenceDiff(canvas, panel))
        #expect(diff.ink == 1)
        #expect(diff.differing == 1)
        #expect(strict.referenceDiff(panel, canvas)?.score == 1)
        #expect(strict.referenceDiff(canvas, canvas)?.ink == 0)
        #expect(strict.referenceDiff(panel, panel)?.differing == 0)
    }

    @Test(arguments: [0, 8, 10, 32])
    func sensitivityIncludesPaleColorsButStillRequiresADifferenceAboveTheThreshold(_ threshold: Int) throws {
        let options = try Self.parse(["--channel-threshold", String(threshold), "panel.svg"])
        let canvas = Bitmap.white(width: 1, height: 1)
        func tint(_ change: Int) -> Bitmap {
            Bitmap(width: 1, height: 1, pixels: [255, UInt8(255 - change), 255, 255])
        }
        #expect(options.referenceDiff(canvas, tint(threshold))?.differing == 0)
        #expect(options.referenceDiff(canvas, tint(threshold + 1))?.differing == 1)
    }

    @Test
    func oldAndNewReportsCanBeReadTogether() throws {
        let old = Data(
            """
            {"swiftdraw":"fork","base":"upstream","head":"fork","engine":"WebKit","os":"macOS",
             "scale":2,"tolerance":0.5,"match":1,"fontSmoothing":false,"textReference":"webkit",
             "generated":0,"results":[]}
            """.utf8
        )
        var scores = try JSONDecoder().decode(ScoresReport.self, from: old)
        var comparison = try JSONDecoder().decode(CompareReport.self, from: old)
        #expect(scores.channelThreshold == nil)
        #expect(comparison.channelThreshold == nil)
        scores.channelThreshold = 8
        comparison.channelThreshold = 0
        let encodedScores = try JSONEncoder().encode(scores)
        let encodedComparison = try JSONEncoder().encode(comparison)
        #expect(try JSONDecoder().decode(ScoresReport.self, from: encodedScores).channelThreshold == 8)
        #expect(try JSONDecoder().decode(CompareReport.self, from: encodedComparison).channelThreshold == 0)
    }

    @Test
    func compare() throws {
        let o = try Self.parse([
            "compare", "--base", "0.30.0", "--head", "main", "--resvg", "--tolerance", "1", "a.svg", "b.svg",
        ])
        #expect(o.command == .compare)
        #expect(o.base == "0.30.0")
        #expect(o.head == "main")
        #expect(o.resvgCLI)
        #expect(o.resvgPNG == nil)
        #expect(o.tolerance == 1)
        #expect(o.inputs.count == 2)
    }

    @Test
    func checksExistingRenders() throws {
        let options = try Self.parse(["check", "regions.json", "renders"])
        #expect(options.command == .check)
        #expect(options.inputs.map(\.lastPathComponent) == ["regions.json", "renders"])
    }

    @Test(arguments: [1, 2, 3])
    func checksStandalonePNGsAtExplicitScale(_ scale: Int) throws {
        let options = try Self.parse(["check-png", "--scale", String(scale), "regions.json", "captures"])
        #expect(options.command == .checkPNG)
        #expect(options.scale == scale)
        #expect(options.inputs.map(\.lastPathComponent) == ["regions.json", "captures"])
    }

    @Test
    func resvgSources() throws {
        let sibling = try Self.parse(["--resvg-png", "sibling", "a.svg"])
        #expect(sibling.resvgPNG == .sibling)
        #expect(!sibling.resvgCLI)
        #expect(sibling.usesResvg)
        #expect(try Self.parse(["--resvg-png", "pngs", "a.svg"]).resvgPNG == .directory(URL(fileURLWithPath: "pngs")))
        let o = try Self.parse(["--resvg-path", "/opt/resvg", "a.svg"])
        #expect(o.resvgCLI)
        #expect(o.resvgPath == URL(fileURLWithPath: "/opt/resvg"))
    }

    @Test(arguments: [
        ["--resvg", "--resvg-png", "sibling", "a.svg"],
        ["--resvg-png", "sibling", "--resvg", "a.svg"],
        ["--resvg-png", "sibling", "--resvg-path", "/opt/resvg", "a.svg"],
    ])
    func resvgPNGWithCLIFallback(_ args: [String]) throws {
        let o = try Self.parse(args)
        #expect(o.resvgPNG == .sibling)
        #expect(o.resvgCLI)
    }

    @Test
    func rendererPaths() throws {
        let o = try Self.parse([
            "--swiftdraw-path", "/bin/sd", "--webkit-render-path", "/bin/wr", "--no-cache", "a.svg",
        ])
        #expect(o.swiftdrawPath == URL(fileURLWithPath: "/bin/sd"))
        #expect(o.webkitRenderPath == URL(fileURLWithPath: "/bin/wr"))
        #expect(!o.useCache)
    }

    @Test(arguments: [
        // hasPNGs, hasCLI, text, expected
        (true, true, false, true),  // PNG when usable, the CLI otherwise
        (true, true, true, false),  // text always goes to the CLI: the PNGs use other fonts
        (true, false, true, true),  // no CLI: text is compared against the PNG, and the summary says so
        (false, true, false, false),
        (false, true, true, false),
    ])
    func resvgPNGOrCLI(hasPNGs: Bool, hasCLI: Bool, text: Bool, expected: Bool) {
        #expect(Options.prefersResvgPNG(hasPNGs: hasPNGs, hasCLI: hasCLI, text: text) == expected)
    }

    @Test(arguments: [
        [],  // no inputs
        ["missing.svg"],  // no such file (and not a command)
        ["help", "score"],  // unknown subcommands are not files
        ["--scale", "1.5", "a.svg"],  // swiftdrawcli takes 1x, 2x or 3x
        ["--scale", "4", "a.svg"],
        ["--match", "0", "a.svg"],
        ["--jobs", "0", "a.svg"],
        ["--jobs", "-1", "a.svg"],
        ["--jobs", "2.5", "a.svg"],
        ["--tolerance", "-1", "a.svg"],
        ["--bogus", "a.svg"],
        ["check", "regions.json"],
        ["check", "regions.json", "missing-dir"],
        ["check", "regions.json", "report", "--resvg"],
        ["check-png", "regions.json", "captures"],
        ["check-png", "--scale", "0", "regions.json", "captures"],
        ["check-png", "--scale", "1.5", "regions.json", "captures"],
        ["check-png", "--scale", "4", "regions.json", "captures"],
        ["check-png", "--scale", "2", "regions.json", "missing-dir"],
        ["check-png", "--scale", "2", "regions.json", "captures", "--resvg"],
        ["--base", "main", "a.svg"],  // --base is for compare
        ["--head", "main", "--swiftdraw-path", "/bin/sd", "a.svg"],
        ["a.svg", "--head"],  // missing value
    ])
    func rejects(_ args: [String]) {
        #expect(throws: Options.Error.self) {
            try Options.parse(args, fileExists: { !["missing.svg", "missing-dir", "help", "score"].contains($0) })
        }
    }

    @Test
    func directoriesListTheirSVGsRecursivelyByRelativePath() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OptionsTests-\(UUID().uuidString)")
        let fm = FileManager.default
        for sub in ["text/text-anchor", "a", ".hidden"] {
            try fm.createDirectory(at: dir.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        defer { try? fm.removeItem(at: dir) }
        for name in [
            "b.svg", "a.SVG", "c.png", "text/text-anchor/simple-case.svg", "text/text-anchor/simple-case.png",
            "a/z.svg", ".hidden/x.svg", ".dot.svg",
        ] {
            try Data().write(to: dir.appendingPathComponent(name))
        }
        var o = Options()
        o.inputs = [dir, dir.appendingPathComponent("b.svg")]
        let files = o.svgFiles()
        #expect(files.map(\.name) == ["a", "a/z", "b", "text/text-anchor/simple-case", "b"])
        #expect(files[3].url.lastPathComponent == "simple-case.svg")
    }
}
