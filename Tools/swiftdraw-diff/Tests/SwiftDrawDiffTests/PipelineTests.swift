// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDiffCore
import Testing
@testable import swiftdraw_diff

struct PipelineTests {
    private let fm = FileManager.default
    private let data = Data("<svg/>".utf8)

    private func directory() throws -> URL {
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    @Test(arguments: ["--swiftdraw-path", "--webkit-render-path", "--resvg-path"])
    func suppliedPathsMustLeadToExecutableFiles(_ flag: String) throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("renderer")
        let options = try Options.parse([flag, file.path, root.path])
        #expect(throws: ToolError.self) { try Session.validateExecutables(options) }
        try data.write(to: file)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(throws: ToolError.self) { try Session.validateExecutables(options) }
        try fm.removeItem(at: file)
        try fm.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(throws: ToolError.self) { try Session.validateExecutables(options) }
        try fm.removeItem(at: file)
        try fm.createSymbolicLink(at: file, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        try Session.validateExecutables(options)
    }

    @Test(arguments: ["exit 70", "kill -TERM $$", "exit 0"])
    func onlyAnOrdinaryRejectionBelongsToOneFile(_ command: String) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let shell = URL(fileURLWithPath: "/bin/sh")
        let png = root.appendingPathComponent("map.png")
        do {
            let result = try await renderPNG(shell, arguments: ["-c", command], name: "map", to: png)
            #expect(command == "exit 70")
            #expect(!result.rendered)
            #expect(result.error?.contains("70") == true)
        } catch let error as ToolError {
            #expect(command != "exit 70")
            #expect(error.description.contains("map"))
            #expect(error.description.contains(command == "exit 0" ? "image" : "signal"))
        }
    }

    @Test(arguments: ["swiftdraw", "resvg"], [false, true])
    func aLostExecutableCannotHideBehindABadCacheEntry(_ role: String, partial: Bool) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let file = InputFile(
            name: "map",
            svg: root.appendingPathComponent("map.svg"),
            data: data,
            hash: "x",
            text: false
        )
        let cache = RenderCache(root: root.appendingPathComponent("cache"))
        let missing = root.appendingPathComponent("missing")
        let png = root.appendingPathComponent("map.png")
        let size = PointSize(width: 1, height: 1)
        let old = root.appendingPathComponent("old.png")
        if partial { try Bitmap.white(width: 1, height: 1).pngData().dropLast(12).write(to: old) }
        let result = partial ? RenderResult.ok : .failed("old")
        if role == "swiftdraw" {
            let meta = SwiftDrawRenderer.CachedResult(result: result, size: size)
            cache.store(role, "x-1x1", meta: meta, png: partial ? old : nil)
            let cli = SwiftDrawRenderer(binary: missing, label: role, cacheID: role)
            await #expect(throws: ToolError.self) {
                _ = try await cli.render(file, size: size, scale: 1, cache: cache, to: png)
            }
        } else {
            cache.store(role, "x-1x1", meta: result, png: partial ? old : nil)
            let cli = ResvgRenderer(png: nil, cli: missing, label: role, cacheID: role)
            await #expect(throws: ToolError.self) {
                _ = try await cli.render(file, pixels: (1, 1), scale: 1, cache: cache, to: png)
            }
        }
    }

    @Test(arguments: [false, true])
    func preRenderedPNGsRequireIntactChunks(_ partial: Bool) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("map.svg")
        let file = InputFile(name: "map", svg: source, data: data, hash: "x", text: false)
        let bytes = try Bitmap.white(width: 1, height: 1).pngData()
        try (partial ? bytes.dropLast(12) : bytes).write(to: root.appendingPathComponent("map.png"))
        let output = root.appendingPathComponent("copy.png")
        let reference = ResvgRenderer(png: .sibling, cli: nil, label: "resvg", cacheID: nil)
        let result = try await reference.render(
            file,
            pixels: (1, 1),
            scale: 1,
            cache: RenderCache(root: nil),
            to: output
        )
        #expect(result.rendered == !partial)
        #expect(fm.fileExists(atPath: output.path) == !partial)
    }

    @Test(arguments: ["complete", "headerOnly", "missingEnd", "cutBeforeEnd", "damagedPixels"])
    func aSuccessExitNeedsAnIntactPNGBeforeCaching(_ scenario: String) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let png = root.appendingPathComponent("map.png")
        var bytes = try Bitmap.white(width: 32, height: 32).pngData()
        let payload = try #require(bytes.range(of: Data("IDAT".utf8))).upperBound
        switch scenario {
        case "headerOnly": bytes = bytes.prefix(payload)
        case "missingEnd": bytes = bytes.dropLast(12)
        case "cutBeforeEnd": bytes = bytes.prefix(payload + 1) + bytes.suffix(12)
        case "damagedPixels": bytes[payload] ^= 1
        default: break
        }
        try bytes.write(to: png)
        let file = InputFile(
            name: "map",
            svg: root.appendingPathComponent("map.svg"),
            data: data,
            hash: "x",
            text: false
        )
        let cache = RenderCache(root: root.appendingPathComponent("cache"))
        let cli = SwiftDrawRenderer(binary: URL(fileURLWithPath: "/usr/bin/true"), label: "stub", cacheID: "test")
        do {
            let result = try await cli.render(file, size: nil, scale: 1, cache: cache, to: png)
            #expect(scenario == "complete")
            #expect(result.0 == .ok)
            #expect(result.1 == PointSize(width: 32, height: 32))
        } catch let error as ToolError {
            #expect(scenario != "complete")
            #expect(error.description.contains("map"))
        }
        let saved = cache.lookup("test", "x-natural", as: SwiftDrawRenderer.CachedResult.self)
        #expect((saved?.png != nil) == (scenario == "complete"))
    }

    @Test(
        arguments: [
            (.report, "swiftdraw"), (.report, "webkit"), (.report, "resvg"),
            (.compare, "head"), (.compare, "base"), (.compare, "webkit"), (.compare, "resvg"),
        ] as [(Options.Command, String)]
    )
    func eachRendererNeedsSomeUsableOutput(_ command: Options.Command, _ role: String) throws {
        var options = Options()
        options.command = command
        options.resvgCLI = true
        let failures: [(name: String, errors: [String: String]?)] = [
            ("broken", [role: "rejected"]), ("valid", [role: "unreadable image"]),
        ]
        #expect(throws: ToolError.self) { try Pipeline.requireImages(failures, options: options) }
        let rejected = [
            "head": "invalid", "base": "invalid", "swiftdraw": "invalid", "webkit": "invalid", "resvg": "invalid",
        ]
        try Pipeline.requireImages([("broken", rejected), ("valid", nil)], options: options)
    }

    @Test
    func aReportCannotSucceedWhenTheCandidateRejectsEveryInput() async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let svg = root.appendingPathComponent("map.svg")
        try data.write(to: svg)
        let out = root.appendingPathComponent("report")
        let options = try Options.parse(["--swiftdraw-path", "/usr/bin/false", "--out", out.path, svg.path])
        let cache = RenderCache(root: root.appendingPathComponent("cache"))
        let image = root.appendingPathComponent("reference.png")
        try Bitmap.white(width: 2, height: 2).writePNG(to: image)
        let entry = WebKitManifestEntry(
            name: "map",
            status: "rendered",
            width: 2,
            height: 2,
            layoutWidth: 1,
            layoutHeight: 1
        )
        cache.store("test", RenderCache.hash(data), meta: entry, png: image)
        let webkit = WebKitRenderer(binary: URL(fileURLWithPath: "/usr/bin/true"), version: "1", cacheID: "test")
        let session = Session(options: options, repo: Repo(root: root), cache: cache, webkit: webkit, resvg: nil)
        await #expect(throws: ToolError.self) { try await Reporter(session: session).run() }
        #expect(!fm.fileExists(atPath: out.appendingPathComponent("scores.json").path))
    }

    @Test(arguments: ["CommandLine", "SwiftDraw", "WOFF", "DOM"])
    func reportLabelsIncludeEachLocalTarget(_ target: String) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        try await git(["init", "--quiet"], in: root)
        let repo = Repo(root: root)
        try data.write(to: root.appendingPathComponent("drawing.svg"))
        #expect(try await !repo.hasRendererChanges())
        let folder = root.appendingPathComponent(target)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data().write(to: folder.appendingPathComponent("Changed.swift"))
        #expect(try await repo.hasRendererChanges())
        try await git(["add", "--force", "--", target], in: root)
        #expect(try await repo.hasRendererChanges())
    }

    @Test(arguments: [Options.Command.report, .compare])
    func explicitOutputPreservesExistingReport(command: Options.Command) throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        let saved = folder.appendingPathComponent("original.svg")
        try data.write(to: saved)
        let options = try Options.parse([command.rawValue, "--out", folder.path, saved.path])
        #expect(throws: ToolError.self) { try OutputDirs.prepare(options, in: Repo(root: folder)) }
        #expect(try Data(contentsOf: saved) == data)
        #expect(try fm.contentsOfDirectory(atPath: folder.path) == ["original.svg"])
    }

    @Test(
        arguments: [
            "missing", "duplicate", "wrong", "lostPNG", "partial", "cacheOnly", "partialCache", "failure", "complete",
        ]
    )
    func referenceResultsMustAccountForEveryJob(_ scenario: String) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("map.svg")
        let svg = self.data
        try svg.write(to: source)
        let file = InputFile(name: "map", svg: source, data: svg, hash: RenderCache.hash(svg), text: false)
        let data = try Bitmap.white(width: 1, height: 1).pngData()
        let cache = RenderCache(root: root.appendingPathComponent("cache"))
        let folder = root.appendingPathComponent("webkit")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        // Prepopulate the helper's scratch output. The stand-in exits successfully without touching it.
        let helper = WebKitRenderer(binary: URL(fileURLWithPath: "/usr/bin/true"), version: "1", cacheID: "test")
        var entry = WebKitManifestEntry(name: "0-map", status: "rendered", width: 1, height: 1)
        if scenario == "wrong" { entry.name = "extra" }
        if scenario == "failure" { entry.status = "failed" }
        let entries = scenario == "missing" ? [] : (scenario == "duplicate" ? [entry, entry] : [entry])
        try JSONEncoder().encode(entries).write(to: folder.appendingPathComponent("manifest.json"))
        if scenario == "cacheOnly" {
            cache.store("test", file.hash, meta: entry, png: nil)
        }
        if scenario == "partialCache" {
            let bad = root.appendingPathComponent("old.png")
            try data.dropLast(12).write(to: bad)
            cache.store("test", file.hash, meta: entry, png: bad)
        }
        if ["complete", "cacheOnly", "partialCache", "duplicate"].contains(scenario) {
            try data.write(to: folder.appendingPathComponent("0-map.png"))
        }
        if scenario == "partial" { try data.dropLast(12).write(to: folder.appendingPathComponent("0-map.png")) }
        let image = root.appendingPathComponent("map.png")
        let valid = ["complete", "cacheOnly", "partialCache", "failure"].contains(scenario)
        let results: [String: WebKitManifestEntry]
        do {
            results = try await helper.render([file], options: Options(), cache: cache, into: root, scratch: root)
        } catch {
            if valid { throw error }
            #expect(!fm.fileExists(atPath: image.path))
            return
        }
        #expect(valid)
        entry.name = file.name
        #expect(results == [file.name: entry])
        if entry.rendered {
            #expect(try Data(contentsOf: image) == data)
        } else {
            #expect(!fm.fileExists(atPath: image.path))
        }
    }

    @Test
    func emptyOutputMustAlsoBeNew() throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        var options = Options()
        options.out = folder
        #expect(throws: ToolError.self) { try OutputDirs.prepare(options, in: Repo(root: folder)) }
        #expect(try fm.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test(arguments: [Options.Command.report, .compare])
    func onlyImplicitOutputReplacesScratchReports(command: Options.Command) throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        let repo = Repo(root: folder)
        var options = Options()
        options.command = command
        let first = try OutputDirs.prepare(options, in: repo)
        let saved = first.root.appendingPathComponent("last.json")
        try data.write(to: saved)
        options.out = first.root
        #expect(throws: ToolError.self) { try OutputDirs.prepare(options, in: repo) }
        #expect(try Data(contentsOf: saved) == data)
        options.out = nil
        let next = try OutputDirs.prepare(options, in: repo)
        #expect(next.root == first.root)
        #expect(!fm.fileExists(atPath: saved.path))
        #expect(fm.fileExists(atPath: next.base.path) == (command == .compare))
        #expect(fm.fileExists(atPath: next.head.path))
    }

    @Test
    func danglingLinkIsAnExistingOutput() throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        let link = folder.appendingPathComponent("report")
        let target = folder.appendingPathComponent("elsewhere")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        var options = Options()
        options.out = link
        #expect(throws: ToolError.self) { try OutputDirs.prepare(options, in: Repo(root: folder)) }
        #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == target.path)
        #expect(!fm.fileExists(atPath: target.path))
    }

    @Test
    func newOutputPreservesSourceBytesAndNestedNames() throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appendingPathComponent("input")
        try fm.createDirectory(at: source.appendingPathComponent("icons"), withIntermediateDirectories: true)
        try data.write(to: source.appendingPathComponent("icons/icon.svg"))
        let output = folder.appendingPathComponent("reports/current")
        let options = try Options.parse(["compare", "--resvg", "--out", output.path, source.path])
        let dirs = try OutputDirs.prepare(options, in: Repo(root: folder))
        let inputs = try Pipeline.inputs(options, dirs: dirs, base: true)
        #expect(inputs.map(\.name) == ["icons/icon"])
        #expect(inputs.first?.hash == RenderCache.hash(data))
        #expect(try Data(contentsOf: dirs.svg.appendingPathComponent("icons/icon.svg")) == data)
        #expect(fm.fileExists(atPath: dirs.resvg.appendingPathComponent("icons").path))
    }

    @Test
    func missingInputCannotBecomeAnEmptySVG() throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appendingPathComponent("image.svg")
        try data.write(to: source)
        let options = try Options.parse([source.path])
        let dirs = try OutputDirs.prepare(options, in: Repo(root: folder))
        try fm.removeItem(at: source)
        #expect(throws: CocoaError.self) { try Pipeline.inputs(options, dirs: dirs, base: false) }
        #expect(try fm.contentsOfDirectory(atPath: dirs.svg.path).isEmpty)
    }

    @Test
    func archiveCollisionCannotReplaceAnotherInput() throws {
        let folder = try directory()
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appendingPathComponent("image.svg")
        try data.write(to: source)
        let options = try Options.parse([source.path])
        let dirs = try OutputDirs.prepare(options, in: Repo(root: folder))
        let saved = dirs.svg.appendingPathComponent("image.svg")
        let previous = Data("<svg width='12'/>".utf8)
        try previous.write(to: saved)
        #expect(throws: CocoaError.self) { try Pipeline.inputs(options, dirs: dirs, base: false) }
        #expect(try Data(contentsOf: saved) == previous)
    }
}
