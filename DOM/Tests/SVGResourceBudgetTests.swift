// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM
import Testing

struct SVGResourceBudgetTests {
    @Test
    func firstFailureWinsEvenIfAParserRecovers() {
        var limits = SVGResourceLimits.default
        limits.maxElements = 1
        #expect(throws: SVGResourceLimitError(resource: .elements, limit: 1)) {
            try SVGResourceBudget.run(configuration: limits) {
                #expect(SVGResourceBudget.consume(.elements, 1))
                #expect(!SVGResourceBudget.consume(.elements, 1))
                #expect(!SVGResourceBudget.spend(Int.max))
                throw DOMXMLParser.Error.invalid
            }
        }
        #expect(SVGResourceBudget.current == nil)
    }

    @Test
    func peakChargesAreReusableAndTotalsCannotOverflow() {
        var limits = SVGResourceLimits.default
        limits.maxDepth = 2
        limits.maxWork = Int.max
        #expect(throws: SVGResourceLimitError(resource: .work, limit: Int.max)) {
            try SVGResourceBudget.run(configuration: limits) {
                #expect(SVGResourceBudget.allows(.depth, 2))
                #expect(SVGResourceBudget.allows(.depth, 2))
                #expect(SVGResourceBudget.spend(Int.max))
                #expect(!SVGResourceBudget.spend())
            }
        }
    }

    @Test
    func nestedLoadsCannotBypassParentLimits() {
        var limits = SVGResourceLimits.untrusted
        limits.maxWork = 2
        #expect(throws: SVGResourceLimitError(resource: .work, limit: 2)) {
            try SVGResourceBudget.run(configuration: limits) {
                #expect(SVGResourceBudget.spend())
                _ = try? SVGResourceBudget.run(configuration: .default) {
                    #expect(!SVGResourceBudget.spend(2))
                }
            }
        }
    }

    @Test
    func independentConcurrentLoads() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 1...50 {
                group.addTask {
                    var limits = SVGResourceLimits.default
                    limits.maxWork = i
                    try SVGResourceBudget.run(configuration: limits) {
                        #expect(SVGResourceBudget.spend(i))
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    @Test
    func cancellationEscapesNonThrowingCallbacks() async {
        let task = Task {
            try SVGResourceBudget.run(configuration: .untrusted) {
                withUnsafeCurrentTask { $0?.cancel() }
                #expect(!SVGResourceBudget.spend())
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
