// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
@testable import SwiftDrawDOM
import Testing

struct SVGLocalFileTests {
    @Test
    func allocationIncludesPriorChargesInEveryEnclosingOperation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).svg")
        let data = Data(repeating: 32, count: 70_000)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var limits = SVGResourceLimits.default
        limits.maxInputBytes = data.count + 1
        let result = try SVGResourceBudget.run(configuration: limits) {
            try SVGResourceBudget.charge(.inputBytes, 1)
            return try SVGLocalFile.contents(of: url)
        }
        #expect(result == data)
        let error = SVGResourceLimitError(resource: .inputBytes, limit: limits.maxInputBytes)
        #expect(throws: error) {
            try SVGResourceBudget.run(configuration: limits) {
                try SVGResourceBudget.charge(.inputBytes, 2)
                return try SVGResourceBudget.run(configuration: .default) {
                    try SVGLocalFile.contents(of: url)
                }
            }
        }
    }

    @Test
    func preflightRejectsOverflowEvenWithAnUnlimitedAllowance() {
        var limits = SVGResourceLimits.default
        limits.maxInputBytes = .max
        #expect(throws: SVGResourceLimitError(resource: .inputBytes, limit: .max)) {
            try SVGResourceBudget.run(configuration: limits) {
                try SVGResourceBudget.checkInputSize(.max, appending: 1)
            }
        }
    }
}
