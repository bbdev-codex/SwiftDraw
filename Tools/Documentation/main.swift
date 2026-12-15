// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
//
// Run check.py to supply the declarations from the guides and their package pin.

import CoreGraphics
import Foundation
import SwiftDraw

private enum Failure: Error {
    case context, missingRedFill, missingPage, ignoredDiagnostic
}

private func checkFill(_ draw: (CGContext) throws -> Void) throws {
    guard
        let context = CGContext(
            data: nil,
            width: 128,
            height: 128,
            bitsPerComponent: 8,
            bytesPerRow: 512,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else { throw Failure.context }
    try draw(context)
    guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.context }
    let index = 64 * context.bytesPerRow + 64 * 4
    guard pixels[index] == 255, pixels[index + 1] == 0, pixels[index + 2] == 0, pixels[index + 3] == 255 else {
        throw Failure.missingRedFill
    }
}

private func checkExamples() throws {
    let input = URL(fileURLWithPath: "input.svg")
    let data = Data(
        """
        <svg width="8" height="8"><rect width="8" height="8" fill="red"/></svg>
        """.utf8
    )
    try data.write(to: input)
    let svg = try SVG(parsing: data, limits: .untrusted)
    let size = CGSize(width: 128, height: 128)
    try checkFill { try drawIcon(data, into: $0) }
    try checkFill { try paint(svg, into: $0, size: size) }

    let pdf = try renderPage(from: input)
    guard let provider = CGDataProvider(data: pdf as CFData),
        let page = CGPDFDocument(provider)?.page(at: 1),
        page.getBoxRect(.mediaBox).size == CGSize(width: 360, height: 360)
    else { throw Failure.missingPage }
    try checkFill { context in
        context.scaleBy(x: 128.0 / 360, y: 128.0 / 360)
        replay(svg, page, into: context)
    }

    try Data("<svg width='8' height='8'><unknown/></svg>".utf8).write(to: input)
    do {
        _ = try renderPage(from: input)
        throw Failure.ignoredDiagnostic
    } catch ArtworkError.missingContent {
        print("Checked bitmap drawing, PDF output and recovery after skipped content")
    }
}

do {
    try checkExamples()
} catch {
    print("Example check failed", error)
    exit(EXIT_FAILURE)
}
