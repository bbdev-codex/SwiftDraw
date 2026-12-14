import Foundation
import SwiftDrawDiffCore

/// Print every check failure for the candidate and a summary for each renderer.
/// Reference failures inform visual review without changing the candidate's exit status.
func checkRegions(manifest: URL, directory: URL) throws -> Int32 {
    let report = try RegionReport(manifest: Data(contentsOf: manifest), directory: directory)
    let output = directory.appendingPathComponent("checks.json")
    try JSONEncoder.report.encode(report).write(to: output, options: .atomic)
    let groups = Dictionary(grouping: report.results, by: \.renderer)
    for (renderer, results) in groups.sorted(by: { $0.key < $1.key }) {
        let checks = results.flatMap(\.measurements)
        let missing = results.count { $0.error != nil }
        print("\(renderer): \(checks.count { $0.passed })/\(checks.count) checks passed, \(missing) unavailable images")
    }
    let failures = report.results.filter { $0.renderer == report.candidate && !$0.passed }
    for result in failures {
        if let error = result.error { print("\(result.file)  \(error)") }
        for check in result.measurements where !check.passed {
            print("\(result.file)  \(check.label)  \(String(format: "%.2f", check.coverage))% coverage")
        }
    }
    print("Checks: \(output.path)")
    return failures.isEmpty ? 0 : 1
}
