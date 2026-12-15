public import Foundation

/// Measures individual features even when their area is too small to affect an image's overall score.
/// A completed report and standalone PNGs share the same point rectangles and expected colours.
public struct RegionReport: Encodable, Sendable {
    public let scale: Int
    public let candidate: String
    public let results: [Result]
    let expectations: [String: Fixture]

    public struct Result: Encodable, Sendable {
        public let renderer: String
        public let file: String
        public let error: String?
        /// The unpadded pixel size for resvg's aspect-ratio fitting, when necessary.
        public var originalPixels: [Int]? = nil
        public let measurements: [Measurement]
        public var passed: Bool { error == nil && measurements.allSatisfy(\.passed) }
    }

    public struct Measurement: Encodable, Sendable {
        public let label: String
        public let coverage: Double
        public let passed: Bool
    }

    struct Fixture: Codable, Sendable {
        let size: [Int]
        let checks: [Region]

        func validate(file: String, scale: Int) throws {
            let parts = file.split(separator: "/", omittingEmptySubsequences: false)
            guard !file.contains("\0"), !parts.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." }),
                size.count == 2, size.allSatisfy({ (1...(4096 / scale)).contains($0) }),
                !checks.isEmpty, Set(checks.map(\.label)).count == checks.count
            else {
                throw Options.Error("Invalid fixture name, dimensions or checks for '\(file)'")
            }
            for region in checks {
                guard !region.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    region.rect.count == 4, region.rect.allSatisfy({ (0...4096).contains($0) }),
                    region.rect[2] > 0, region.rect[3] > 0,
                    region.rect[0] + region.rect[2] <= size[0], region.rect[1] + region.rect[3] <= size[1],
                    region.rgb != nil, (0...254).contains(region.tolerance),
                    region.coverage.count == 2, region.coverage[0] >= 0, region.coverage[1] <= 100,
                    region.coverage[0] <= region.coverage[1], region.coverage != [0, 100]
                else { throw Options.Error("Invalid check '\(region.label)' for '\(file)'") }
            }
        }
    }

    struct Region: Codable, Sendable {
        let label: String
        /// x, y, width, height from the top left in points, before the report's pixel scale.
        let rect: [Int]
        let color: String
        /// SwiftDraw fork change. Defaults to white for the same background as the pixel diff.
        let matte: Bitmap.Matte?
        /// Inclusive maximum distance in each 8-bit sRGB channel after composition.
        let tolerance: Int
        /// Inclusive minimum and maximum percentage of the region matching the colour.
        let coverage: [Double]

        var rgb: UInt32? {
            guard color.count == 7, color.first == "#", color.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
            return UInt32(color.dropFirst(), radix: 16)
        }

        func measure(in bitmap: Bitmap, scale: Int) -> Measurement {
            // validate(file:scale:) and the image dimensions have been checked before scanning.
            let rgb = rgb!
            let red = Int(rgb >> 16), green = Int((rgb >> 8) & 255), blue = Int(rgb & 255)
            let x = rect[0] * scale, y = rect[1] * scale
            let width = rect[2] * scale, height = rect[3] * scale
            var count = 0
            for row in y..<(y + height) {
                let offset = (row * bitmap.width + x) * 4
                for i in stride(from: offset, to: offset + width * 4, by: 4) {
                    if abs(Int(bitmap.pixels[i]) - red) <= tolerance,
                        abs(Int(bitmap.pixels[i + 1]) - green) <= tolerance,
                        abs(Int(bitmap.pixels[i + 2]) - blue) <= tolerance
                    {
                        count += 1
                    }
                }
            }
            let percent = Double(count) * 100 / Double(width * height)
            return Measurement(label: label, coverage: percent, passed: (coverage[0]...coverage[1]).contains(percent))
        }
    }

    /// Use the same validated point dimensions in a native replay and its semantic checks.
    package static func sizes(manifest: Data, scale: Int) throws -> [String: PointSize] {
        try validated(manifest, scale: scale).mapValues { PointSize(width: $0.size[0], height: $0.size[1]) }
    }

    private static func validated(_ data: Data, scale: Int) throws -> [String: Fixture] {
        guard (1...3).contains(scale) else { throw Options.Error("Expected a report at scale 1, 2 or 3") }
        let fixtures = try JSONDecoder().decode([String: Fixture].self, from: data)
        guard !fixtures.isEmpty else { throw Options.Error("Empty region manifest") }
        for (file, fixture) in fixtures { try fixture.validate(file: file, scale: scale) }
        return fixtures
    }

    /// Common fields from scores.json, compare.json and pdf-scores.json.
    private struct Summary: Decodable {
        let scale: Int
        let resvg: String?
        let results: [Entry]
        struct Entry: Decodable {
            let name: String
        }
    }

    // SwiftDraw fork change. Standalone PNGs have no renderer subdirectory or scores file.
    private static func summaries(in root: URL) -> [String] {
        ["scores.json", "compare.json", "pdf-scores.json"].filter {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
        }
    }

    package init(manifest: Data, pngDirectory: URL, scale: Int) throws {
        let root = pngDirectory.standardizedFileURL.resolvingSymlinksInPath()
        guard try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true,
            Self.summaries(in: root).isEmpty
        else { throw Options.Error("Expected a standalone PNG directory without a comparison report") }
        let fixtures = try Self.validated(manifest, scale: scale)
        self.init(root: root, scale: scale, fixtures: fixtures, renderers: ["png"])
    }

    public init(manifest: Data, directory: URL) throws {
        let root = directory.standardizedFileURL.resolvingSymlinksInPath()
        let candidates = Self.summaries(in: root)
        guard candidates.count == 1 else {
            throw Options.Error("Expected exactly one of scores.json, compare.json and pdf-scores.json")
        }
        let decoder = JSONDecoder()
        let summary = try decoder.decode(
            Summary.self,
            from: Data(contentsOf: root.appendingPathComponent(candidates[0]))
        )
        let scale = summary.scale
        let fixtures = try Self.validated(manifest, scale: scale)
        let files = Set(summary.results.map(\.name))
        if let missing = fixtures.keys.lazy.filter({ !files.contains($0) }).min() {
            throw Options.Error("Report missing '\(missing)'")
        }

        var renderers: [String]
        switch candidates[0] {
        case "pdf-scores.json": renderers = ["pdf", "direct"]
        case "compare.json": renderers = ["head", "base", "webkit"]
        default: renderers = ["swiftdraw", "webkit"]
        }
        if summary.resvg != nil, candidates[0] != "pdf-scores.json" { renderers.append("resvg") }
        self.init(root: root, scale: scale, fixtures: fixtures, renderers: renderers)
    }

    private init(root: URL, scale: Int, fixtures: [String: Fixture], renderers: [String]) {
        let ordered = fixtures.sorted { $0.key < $1.key }
        self.candidate = renderers[0]
        self.scale = scale
        self.expectations = fixtures
        self.results = renderers.flatMap { renderer in
            let folder = renderer == "png" ? root : root.appendingPathComponent(renderer)
            return ordered.map { file, fixture in
                let url = folder.appendingPathComponent("\(file).png")
                let width = fixture.size[0] * scale, height = fixture.size[1] * scale
                do {
                    guard url.resolvingSymlinksInPath().path.hasPrefix(root.path + "/"),
                        let size = Bitmap.size(of: url, pngOnly: renderer == "png")
                    else { throw Options.Error("Missing or unreadable image") }
                    // resvg fits the original aspect ratio to a whole-point viewport. A fractional
                    // point can round two pixels short at 3×. Preserve native dimensions exactly.
                    let rounding = renderer == "resvg" ? max(1, scale - 1) : 0
                    guard (width - rounding...width).contains(size.width),
                        (height - rounding...height).contains(size.height)
                    else {
                        throw Options.Error("Expected \(width)×\(height), got \(size.width)×\(size.height)")
                    }
                    let data = try Data(contentsOf: url)
                    func bitmap(over matte: Bitmap.Matte) throws -> Bitmap {
                        let decoded = try Bitmap(imageData: data, matte: matte)
                        guard (decoded.width, decoded.height) == size else {
                            throw Options.Error("Decoded size differs from header")
                        }
                        return decoded.fitted(width: width, height: height, matte: matte)
                    }
                    let white = try bitmap(over: .white)
                    let needsBlack = fixture.checks.contains { $0.matte == .black }
                    let black = needsBlack ? try bitmap(over: .black) : white
                    let values = fixture.checks.map { check in
                        check.measure(in: check.matte == .black ? black : white, scale: scale)
                    }
                    var result = Result(renderer: renderer, file: file, error: nil, measurements: values)
                    if size != (width, height) { result.originalPixels = [size.width, size.height] }
                    return result
                } catch {
                    return Result(renderer: renderer, file: file, error: String(describing: error), measurements: [])
                }
            }
        }
    }
}
