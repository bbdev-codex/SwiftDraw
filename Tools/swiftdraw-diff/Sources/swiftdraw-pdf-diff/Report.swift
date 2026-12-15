// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDraw
import SwiftDrawDiffCore

struct PDFReport: Encodable {
    let scale: Int
    let match: Double
    var filterDownsampling = 1
    var results = [Entry]()

    struct Entry: Encodable {
        let name: String
        var pixels: PointSize?
        var pageSize: CGSize?
        var pdfBytes: Int?
        var directTransparent: Bool?
        var pdfTransparent: Bool?
        var missingContent: Bool?
        var white: Double?
        var black: Double?
        var error: String?

        func needsReview(match: Double) -> Bool {
            // Both paths use the same parsed drawing. They can lose the same content and score zero.
            error != nil || missingContent != false || directTransparent != false || pdfTransparent != false
                || max(white ?? 100, black ?? 100) >= match
        }

        var reviewSummary: String {
            var details = [error ?? String(format: "white %.2f%%  black %.2f%%", white ?? 0, black ?? 0)]
            if missingContent == true { details.append("incomplete") }
            if directTransparent == true { details.append("empty direct drawing") }
            if pdfTransparent == true { details.append("empty PDF replay") }
            return details.joined(separator: "  ")
        }
    }

    mutating func append(_ input: Options.SVGInput, viewport: PointSize?, output: URL) {
        var entry = Entry(name: input.name)
        func url(_ folder: String, _ ext: String = "png") throws -> URL {
            let file = output.appendingPathComponent(folder).appendingPathComponent(input.name + "." + ext)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            return file
        }
        do {
            let file = try FileHandle(forReadingFrom: input.url)
            defer { try? file.close() }
            let data = try file.read(upToCount: SVG.Limits.untrusted.maxInputBytes + 1) ?? Data()
            let drawing = try NativeDrawing(
                data: data,
                scale: scale,
                viewport: viewport,
                filterDownsampling: filterDownsampling
            )
            entry.missingContent = drawing.incomplete
            entry.pixels = drawing.pixels
            entry.pageSize = drawing.pageSize
            let direct = try drawing.direct()
            entry.directTransparent = direct.transparent
            try direct.writePNG(to: url("direct"))
            let bytes = try drawing.export()
            try bytes.write(to: url("pages", "pdf"))
            entry.pdfBytes = bytes.count
            let pdf = try drawing.replay(bytes)
            entry.pdfTransparent = pdf.transparent
            try pdf.writePNG(to: url("pdf"))

            func measure(overBlack: Bool) throws -> Double {
                guard
                    let diff = Diff.compare(
                        direct.composite(overBlack: overBlack),
                        pdf.composite(overBlack: overBlack),
                        blur: Diff.blur(scale: scale)
                    )
                else { throw Options.Error("Direct and PDF dimensions differ") }
                if diff.differing != 0 {
                    try diff.image.writePNG(to: url(overBlack ? "diff-black" : "diff-white"))
                }
                return diff.score * 100
            }
            entry.white = try measure(overBlack: false)
            entry.black = try measure(overBlack: true)
        } catch {
            entry.error = String(describing: error)
        }
        results.append(entry)
    }
}

struct PDFCommand {
    static let usage = """
        swiftdraw-pdf-diff --out NEW_DIRECTORY [--scale 1|2|3] [--match PERCENT] [--regions MANIFEST]
                          [--filter-downsampling FACTOR] SVG_OR_DIR...
        Compare direct drawing to a replayed single-page PDF. Defaults to 2× and a 1% review threshold.
        """

    let options: Options
    let output: URL
    let manifest: URL?
    let filterDownsampling: Int

    init(arguments: [String]) throws {
        var iterator = arguments.makeIterator()
        var manifest: URL?
        var filterDownsampling: Int?
        var args = [String]()
        while let flag = iterator.next() {
            switch flag {
            case "--filter-downsampling":
                guard filterDownsampling == nil, let text = iterator.next(), let value = Int(text), value >= 1 else {
                    throw Options.Error("Expected a single positive integer for filter downsampling")
                }
                filterDownsampling = value
            case "--regions":
                guard manifest == nil, let file = iterator.next() else {
                    throw Options.Error("Expected one region manifest")
                }
                manifest = URL(fileURLWithPath: file)
            case "--out", "--scale", "--match":
                guard let value = iterator.next() else { throw Options.Error("Missing value for \(flag)") }
                args += [flag, value]
            case _ where flag.hasPrefix("-"):
                throw Options.Error("Unknown option \(flag)")
            default: args.append(flag)
            }
        }
        let options = try Options.parse(args)
        guard let output = options.out, options.command == .report else { throw Options.Error(Self.usage) }
        self.options = options
        self.output = output
        self.manifest = manifest
        self.filterDownsampling = filterDownsampling ?? 1
    }

    func run() throws -> Int32 {
        let inputs = options.svgFiles()
        let names = Set(inputs.map { $0.name.lowercased() })
        guard !inputs.isEmpty, inputs.count == names.count else {
            throw Options.Error("Expected SVG files with unique relative paths")
        }
        let sizes =
            try manifest.map { try RegionReport.sizes(manifest: Data(contentsOf: $0), scale: options.scale) } ?? [:]
        guard Set(sizes.keys).isSubset(of: Set(inputs.map(\.name))) else {
            throw Options.Error("A manifest entry has no matching input")
        }
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        var report = PDFReport(scale: options.scale, match: options.match, filterDownsampling: filterDownsampling)
        for input in inputs {
            autoreleasepool { report.append(input, viewport: sizes[input.name], output: output) }
        }
        try JSONEncoder.report.encode(report).write(
            to: output.appendingPathComponent("pdf-scores.json"),
            options: .atomic
        )
        let review = report.results.filter { $0.needsReview(match: options.match) }
        for entry in review {
            print("\(entry.name)  \(entry.reviewSummary)")
        }
        print("Review \(review.count)/\(inputs.count) files at \(options.scale)× in \(output.path)")
        let checks = try manifest.map { try checkRegions(manifest: $0, directory: output) } ?? 0
        return review.isEmpty ? checks : 1
    }
}
