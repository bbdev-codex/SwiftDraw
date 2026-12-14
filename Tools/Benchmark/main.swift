// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
// A fresh process measures one input. Repeat with the same executable and samples for comparisons.
import CoreGraphics
import Darwin
import Foundation
import SwiftDraw

struct Record: Codable {
    let sample: String
    let inputBytes: Int
    let width: Int
    let height: Int
    var parseMS = [Double]()
    var drawMS = [Double]()
    var repeatMS = [Double]()
    var pdfMS = [Double]()
    var pdfBytes = 0
    var peakResidentBytes = 0
}

func time<T>(_ operation: () -> T) -> (T, Double) {
    let start = DispatchTime.now().uptimeNanoseconds
    let result = operation()
    return (result, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
}

func draw(_ svg: SVG, width: Int, height: Int) {
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    context.draw(svg, in: CGRect(x: 0, y: 0, width: width, height: height))
    precondition(context.makeImage() != nil)
}

let arguments = Swift.CommandLine.arguments
guard arguments.count == 3, let runs = Int(arguments[2]), (1...10000).contains(runs) else {
    fatalError("Expected a path to one SVG and a repeat count")
}
let file = URL(fileURLWithPath: arguments[1])
let data = try Data(contentsOf: file)
SwiftDraw.Log.handler = SwiftDraw.Log.silent
var result: Record?
for _ in 0..<runs {
    try autoreleasepool {
        let (parsed, parseMS) = time { SVG(data: data) }
        guard let svg = parsed, svg.size.width > 0, svg.size.height > 0, svg.size.width.isFinite,
            svg.size.height.isFinite
        else {
            fatalError("Sample could not be rendered")
        }
        let scale = 1024 / max(svg.size.width, svg.size.height)
        guard scale.isFinite else { fatalError("Unsupported scale") }
        let width = max(1, Int((svg.size.width * scale).rounded()))
        let height = max(1, Int((svg.size.height * scale).rounded()))
        if result == nil {
            result = Record(sample: file.lastPathComponent, inputBytes: data.count, width: width, height: height)
        }
        result!.parseMS.append(parseMS)
        result!.drawMS.append(time { draw(svg, width: width, height: height) }.1)
        result!.repeatMS.append(time { draw(svg, width: width, height: height) }.1)
        let start = DispatchTime.now().uptimeNanoseconds
        let pdf = try svg.pdfData()
        result!.pdfMS.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        precondition(!pdf.isEmpty)
        result!.pdfBytes = pdf.count
    }
}
var stats = rusage()
getrusage(RUSAGE_SELF, &stats)
result!.peakResidentBytes = Int(stats.ru_maxrss)
let encoder = JSONEncoder()
encoder.outputFormatting = .sortedKeys
print(String(decoding: try encoder.encode(result!), as: UTF8.self))
