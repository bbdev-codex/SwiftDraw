// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

/// One synchronous decoder instance tracks the larger of the table stream and the reconstructed
/// sfnt file. The host can impose a smaller aggregate document budget or cancel from the callback.
final class FontExpansionBudget {
    enum Failure: Error {
        case excessiveSize
    }

    // Also bounds all sfnt offsets and their padding before narrowing to 32-bit integers.
    static let maximumBytes = 64 * 1024 * 1024
    private let reserve: (Int) throws -> Void
    private var peak = 0

    init(_ reserve: @escaping (Int) throws -> Void = { _ in }) {
        self.reserve = reserve
    }

    func require(_ size: Int) throws {
        try Task.checkCancellation()
        guard size >= 0 else { throw Failure.excessiveSize }
        guard size > peak else { return }
        try reserve(size - peak)
        guard size <= Self.maximumBytes else { throw Failure.excessiveSize }
        peak = size
    }
}
