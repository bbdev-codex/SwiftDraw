// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
public import Foundation
import SwiftDrawDOM

public extension SVG {
    enum PDFError: Error, Equatable, Sendable {
        case invalidPage
        case cannotCreateContext
        case byteLimitExceeded(Int)
    }

    /// Draws a single page with the specified media box. Keeps fractional dimensions and vector paths.
    /// Apply draw limits independently of the original parse. No partial PDF is returned on failure.
    func pdfData(size pageSize: CGSize? = nil, limits: Limits, maxBytes: Int = 32 * 1024 * 1024) throws -> Data {
        try Task.checkCancellation()
        let size = pageSize ?? size
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else {
            throw PDFError.invalidPage
        }
        let dimension = max(0, limits.maxDimension)
        guard max(size.width, size.height) <= CGFloat(dimension) else {
            throw LimitError(resource: .dimension, limit: dimension)
        }
        let output = BoundedPDFOutput(maxBytes: max(0, maxBytes))
        // Core Graphics may evaluate a pattern only while closing the page or the document.
        // Keep that work in the same scope so a callback failure discards the entire PDF.
        return try SVGExecution.run(limits: limits) {
            try output.data(size: size) { context, page in
                let baseCTM = context.ctm
                context.translateBy(x: 0, y: size.height)
                context.scaleBy(x: 1, y: -1)
                try context.drawWithinBudget(self, in: page, baseCTM: baseCTM)
            }
        }
    }
}

/// CGDataConsumer(data:) can grow without bound. Check each write before retaining it.
private final class BoundedPDFOutput {
    private struct State {
        var bytes = Data()
        var overflow = false
    }

    private let state = Mutex(State())
    private let maxBytes: Int

    init(maxBytes: Int) {
        self.maxBytes = maxBytes
    }

    private func write(_ buffer: UnsafeRawPointer, count: Int) -> Int {
        state.withLock { state in
            guard !state.overflow, count >= 0, count <= maxBytes - state.bytes.count else {
                state.overflow = true
                return 0
            }
            state.bytes.append(buffer.assumingMemoryBound(to: UInt8.self), count: count)
            return count
        }
    }

    func data(size: CGSize, draw: (CGContext, CGRect) throws -> Void) throws -> Data {
        var callbacks = CGDataConsumerCallbacks(
            putBytes: { info, buffer, count in
                guard let info else { return 0 }
                return Unmanaged<BoundedPDFOutput>.fromOpaque(info).takeUnretainedValue().write(buffer, count: count)
            },
            releaseConsumer: nil
        )
        // The consumer never escapes this operation. closePDF flushes every write before the state is checked.
        defer { withExtendedLifetime(self) {} }
        var page = CGRect(origin: .zero, size: size)
        guard
            let consumer = CGDataConsumer(info: Unmanaged.passUnretained(self).toOpaque(), cbks: &callbacks),
            let context = CGContext(consumer: consumer, mediaBox: &page, nil)
        else { throw SVG.PDFError.cannotCreateContext }
        context.beginPage(mediaBox: &page)
        do {
            defer {
                context.endPage()
                context.closePDF()
            }
            try draw(context, page)
        }
        try Task.checkCancellation()
        return try state.withLock { state in
            if state.overflow { throw SVG.PDFError.byteLimitExceeded(maxBytes) }
            guard !state.bytes.isEmpty else { throw SVG.PDFError.cannotCreateContext }
            #if canImport(zlib)
            try QuartzPDFGroups.preserveRGB(in: &state.bytes)
            #endif
            return state.bytes
        }
    }
}
#endif
