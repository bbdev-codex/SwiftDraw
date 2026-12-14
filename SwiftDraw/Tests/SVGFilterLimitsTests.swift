// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct SVGFilterLimitsTests {
    @Test
    func eachMergeAccountsForEveryInput() throws {
        let merge = DOM.Filter.Primitive(effect: .merge, inputs: Array(repeating: .sourceGraphic, count: 32))
        var limits = SVG.Limits.untrusted
        limits.maxWork = 128
        let inputs = try SVGExecution.run(limits: limits) { LayerTree.FilterLayer.makeInputs(for: [merge]) }
        #expect(inputs.first?.count == 32)
        #expect(throws: SVG.LimitError(resource: .work, limit: 128)) {
            _ = try SVGExecution.run(limits: limits) { LayerTree.FilterLayer.makeInputs(for: [merge, merge]) }
        }
    }

    @Test(arguments: [nil, 0] as [Float?])
    func implicitDivisorsChargeTheKernelScan(_ divisor: Float?) throws {
        let matrix = DOM.Filter.ConvolveMatrix(kernelMatrix: Array(repeating: 1, count: 9), divisor: divisor)
        let resolver = LayerTree.FilterResolver(size: .zero)
        var limits = SVG.Limits.untrusted
        limits.maxWork = 17
        #expect(throws: SVG.LimitError(resource: .work, limit: 17)) {
            _ = try SVGExecution.run(limits: limits) { resolver.makeConvolveMatrix(matrix) }
        }
        limits.maxWork += 1
        let effect = try SVGExecution.run(limits: limits) { resolver.makeConvolveMatrix(matrix) }
        guard case let .convolveMatrix(kernel) = effect else {
            Issue.record("Expected a resolved convolution matrix")
            return
        }
        #expect(kernel.divisor == 9)
    }

    @Test
    func cancellationDuringAnEffectStopsTheFollowingPrimitive() async {
        let task = Task {
            let filter = LayerTree.FilterLayer(
                region: .init(x: 0, y: 0, width: 4, height: 4),
                effects: [
                    .gaussianBlur(stdDeviation: 1, stdDeviationY: 1),
                    .gaussianBlur(stdDeviation: 2, stdDeviationY: 2),
                ]
            )
            var calls = 0
            let environment = LayerTree.FilterLayer.Environment(
                transform: .identity,
                blur: { _, _, _ in
                    calls += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            )
            defer { #expect(calls == 1) }
            try SVGExecution.run(limits: .untrusted) {
                _ = filter.evaluate(source: FilterBitmap(width: 4, height: 4), environment: environment)
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
