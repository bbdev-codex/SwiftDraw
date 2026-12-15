package import Foundation

// SwiftDraw fork change. Both native paths must pass a PDF replay. A historical revision
// or a reference engine is only a comparison, so its checks do not change the exit status.
package func checkRegions(manifest: URL, directory: URL) throws -> Int32 {
    let report = try RegionReport(manifest: Data(contentsOf: manifest), directory: directory)
    return try writeChecks(report, to: directory.appendingPathComponent("checks.json"), options: .atomic)
}

// SwiftDraw fork change. Never overwrite a previous check or an input manifest.
package func checkPNGs(manifest: URL, directory: URL, scale: Int) throws -> Int32 {
    let root = directory.standardizedFileURL.resolvingSymlinksInPath()
    let output = root.appendingPathComponent("checks.json")
    guard !FileManager.default.fileExists(atPath: output.path) else {
        throw Options.Error("The PNG directory already contains checks.json")
    }
    let report = try RegionReport(manifest: Data(contentsOf: manifest), pngDirectory: root, scale: scale)
    return try writeChecks(report, to: output, options: .withoutOverwriting)
}

private func writeChecks(_ report: RegionReport, to output: URL, options: Data.WritingOptions) throws -> Int32 {
    try JSONEncoder.report.encode(report).write(to: output, options: options)
    let groups = Dictionary(grouping: report.results, by: \.renderer)
    for (renderer, results) in groups.sorted(by: { $0.key < $1.key }) {
        let checks = results.flatMap(\.measurements)
        let missing = results.count { $0.error != nil }
        print("\(renderer): \(checks.count { $0.passed })/\(checks.count) checks passed, \(missing) unavailable images")
    }
    let failures = report.results.filter {
        ($0.renderer == report.candidate || $0.renderer == "direct") && !$0.passed
    }
    for result in failures {
        if let error = result.error { print("\(result.renderer)  \(result.file)  \(error)") }
        for check in result.measurements where !check.passed {
            print(
                "\(result.renderer)  \(result.file)  \(check.label)  \(String(format: "%.2f", check.coverage))% coverage"
            )
        }
    }
    print("Checks: \(output.path)")
    return failures.isEmpty ? 0 : 1
}
