// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
//
// Development-only, macOS. Generate the same labels at different sizes and line heights,
// then compare their ink centroids in the PNGs produced by swiftdraw-diff.
// See Documentation/ForeignObject.md for the commands and interpretation.

import CoreGraphics
import Foundation
import ImageIO

private let families = ["Helvetica", "Arial", "Times", "Times New Roman", "Menlo", "Courier", "Helvetica Neue"]
private let sizes = [10, 11, 12, 13, 14, 15, 16, 17, 18, 20, 24, 30, 32]
private let lineHeights = ["normal", "1.5", "1.2", "36px"]
private let cellWidth = 125
private let cellHeight = 52
private let width = lineHeights.count * cellWidth
private let height = sizes.count * cellHeight

private enum Failure: Error {
    case usage
    case image(String)
    case dimensions(String)
    case emptyCell(String, Int, Int)
}

private func generate(in directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for family in families {
        var lines = [
            #"<svg xmlns="http://www.w3.org/2000/svg" width="\#(width)" height="\#(height)">"#
        ]
        for (row, size) in sizes.enumerated() {
            for (column, lineHeight) in lineHeights.enumerated() {
                let style = "font-family:\(family);font-size:\(size)px;line-height:\(lineHeight)"
                lines.append(
                    """
                      <foreignObject x="\(column * cellWidth)" y="\(row * cellHeight)" width="\(cellWidth)" height="\(cellHeight)">
                        <div xmlns="http://www.w3.org/1999/xhtml" style="\(style)">Hey</div>
                      </foreignObject>
                    """
                )
            }
        }
        lines.append("</svg>")
        let name = family.replacingOccurrences(of: " ", with: "-")
        let path = directory.appendingPathComponent("\(name).svg")
        try lines.joined(separator: "\n").write(to: path, atomically: true, encoding: .utf8)
    }
}

private struct Cell {
    let x: Double
    let y: Double
    let ink: Double
}

private struct Bitmap {
    private let context: CGContext
    private let name: String
    let scale: Int

    init(_ url: URL) throws {
        self.name = url.lastPathComponent
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw Failure.image(name) }
        let scale = image.width / width
        guard (1...3).contains(scale), image.width == width * scale, image.height == height * scale else {
            throw Failure.dimensions(name)
        }
        guard
            let context = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: 4 * image.width,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { throw Failure.image(name) }
        let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(canvas)
        context.draw(image, in: canvas)
        self.context = context
        self.scale = scale
    }

    /// Black ink on white. A soft threshold limits the influence of antialiasing at the edges.
    /// Return a centroid in CSS pixels so the same comparison works at different output scales.
    func measure(row: Int, column: Int) throws -> Cell {
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.image(name) }
        let x0 = column * cellWidth * scale
        let y0 = row * cellHeight * scale
        var ink = 0.0
        var xSum = 0.0
        var ySum = 0.0
        for y in 0..<(cellHeight * scale) {
            let start = (y0 + y) * context.bytesPerRow + x0 * 4
            for x in 0..<(cellWidth * scale) {
                let weight = max(0, 200.0 - Double(data[start + x * 4]))
                ink += weight
                xSum += weight * Double(x)
                ySum += weight * Double(y)
            }
        }
        guard ink > 0 else { throw Failure.emptyCell(name, row, column) }
        return Cell(x: xSum / ink / Double(scale), y: ySum / ink / Double(scale), ink: ink)
    }
}

private func score(in directory: URL) throws {
    var csv = ["font,size,line_height,scale,delta_x_css_px,delta_y_css_px,ink_ratio"]
    var count = 0
    var total = 0.0
    var maximum = 0.0
    for family in families {
        let name = family.replacingOccurrences(of: " ", with: "-")
        let reference = try Bitmap(directory.appendingPathComponent("webkit/\(name).png"))
        let native = try Bitmap(directory.appendingPathComponent("swiftdraw/\(name).png"))
        guard native.scale == reference.scale else { throw Failure.dimensions(name) }
        for (row, size) in sizes.enumerated() {
            for (column, lineHeight) in lineHeights.enumerated() {
                let expected = try reference.measure(row: row, column: column)
                let actual = try native.measure(row: row, column: column)
                let dx = actual.x - expected.x
                let dy = actual.y - expected.y
                csv.append("\(family),\(size),\(lineHeight),\(native.scale),\(dx),\(dy),\(actual.ink / expected.ink)")
                count += 1
                total += abs(dy)
                maximum = max(maximum, abs(dy))
            }
        }
    }
    try csv.joined(separator: "\n").write(
        to: directory.appendingPathComponent("label-metrics.csv"),
        atomically: true,
        encoding: .utf8
    )
    let mean = total / Double(count)
    print(String(format: "%d labels, mean absolute y error %.4f CSS px, worst %.4f CSS px", count, mean, maximum))
}

do {
    guard CommandLine.arguments.count == 3 else { throw Failure.usage }
    let directory = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    switch CommandLine.arguments[1] {
    case "generate": try generate(in: directory)
    case "score": try score(in: directory)
    default: throw Failure.usage
    }
} catch {
    print("LabelMetrics failed with \(error). Run swift Tools/LabelMetrics/measure.swift generate|score DIRECTORY")
    exit(1)
}
