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

    @Test(arguments: ["missing", "duplicate", "wrong", "lostPNG", "cacheOnly", "failure", "complete"])
    func referenceResultsMustAccountForEveryJob(_ scenario: String) async throws {
        let root = try directory()
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("map.svg")
        try data.write(to: source)
        let file = InputFile(name: "map", svg: source, data: data, hash: RenderCache.hash(data), text: false)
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
        if scenario == "complete" || scenario == "cacheOnly" || scenario == "duplicate" {
            try data.write(to: folder.appendingPathComponent("0-map.png"))
        }
        let image = root.appendingPathComponent("map.png")
        let valid = ["complete", "cacheOnly", "failure"].contains(scenario)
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
