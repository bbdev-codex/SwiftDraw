// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
//
// Run check.py to supply the declarations from the guides and their package pin.

import CoreGraphics
import Foundation
import SwiftDraw

private enum Failure: Error {
    case context, incorrectFill, missingPage, ignoredDiagnostic
}

private func checkFill(red: UInt8 = 255, blue: UInt8 = 0, _ draw: (CGContext) throws -> Void) throws {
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
    guard pixels[index] == red, pixels[index + 1] == 0, pixels[index + 2] == blue, pixels[index + 3] == 255 else {
        throw Failure.incorrectFill
    }
}

private func checkMedia() throws {
    let source = Data(
        """
        <svg width="16" height="16">
          <style>
            :root { --ink: red; --side: 16px }
            @media print { :root { --ink: blue } }
            rect { width: var(--side); height: var(--side); fill: var(--ink) }
          </style>
          <rect width="1" height="1"/>
        </svg>
        """.utf8
    )
    let size = CGSize(width: 128, height: 128)
    for options: SVG.Options in [.default, .printMedia, .default] {
        let drawing = try SVG(parsing: source, options: options, limits: .untrusted)
        let printStyle = options.contains(.printMedia)
        let red: UInt8 = printStyle ? 0 : 255
        let blue: UInt8 = printStyle ? 255 : 0
        try checkFill(red: red, blue: blue) { try paint(drawing, into: $0, size: size) }

        let pdf = try drawing.pdfData(size: size, limits: .untrusted, maxBytes: 256 * 1024)
        guard let provider = CGDataProvider(data: pdf as CFData),
            let document = CGPDFDocument(provider), let page = document.page(at: 1),
            page.getBoxRect(.mediaBox).size == size
        else { throw Failure.missingPage }
        try checkFill(red: red, blue: blue) { replay(drawing, page, into: $0) }
    }
    print("Checked scoped CSS and screen and print colors through PDF replay")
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
    try checkMedia()
} catch {
    print("Example check failed", error)
    exit(EXIT_FAILURE)
}
