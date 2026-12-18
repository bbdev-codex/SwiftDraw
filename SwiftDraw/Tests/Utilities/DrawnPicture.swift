// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
import CoreGraphics
import Foundation
import SwiftDraw
import Testing

/// The pixels of a document, to compare two ways of writing one picture
struct DrawnPicture: Equatable {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    /// - Parameter body: the contents of an `svg` element with the given attributes
    init(_ body: String, attributes: String = #"width="100" height="100""#, options: SVG.Options = .default) throws {
        let source = #"<svg xmlns="http://www.w3.org/2000/svg" \#(attributes)>\#(body)</svg>"#
        let svg = try #require(SVG(data: Data(source.utf8), options: options))
        width = Int(svg.size.width.rounded())
        height = Int(svg.size.height.rounded())
        let context = try CGContextTilingTests.makeContext(width: width, height: height)
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(svg)
        let data = try #require(context.data)
        pixels = Array(UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * height))
    }

    /// Red, green, blue and alpha, from the top left corner
    subscript(x: Int, y: Int) -> [UInt8] {
        let start = (y * width + x) * 4
        return Array(pixels[start..<(start + 4)])
    }

    var isEmpty: Bool { pixels.allSatisfy { $0 == 0 } }

    /// The largest difference of one component
    func difference(from other: Self) -> Int {
        guard width == other.width, height == other.height else { return .max }
        return CGContextTilingTests.maxDifference(pixels, other.pixels)
    }
}
#endif
