// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
#if canImport(zlib)
import zlib
#endif

extension XML {
    /// Accept a single gzip member with a verified checksum and length. Never preallocate from
    /// ISIZE, which is supplied by the author and wraps at 4 GiB.
    static func xmlBytes(_ data: Data) throws -> Data? {
        try SVGResourceBudget.charge(.inputBytes, data.count)
        guard data.isGzip else { return data }
        #if canImport(zlib)
        let limit = max(0, (SVGResourceBudget.current?.limits ?? .default).maxInputBytes)
        guard data.count <= limit, let available = uInt(exactly: data.count) else { return nil }
        var stream = z_stream()
        let size = Int32(MemoryLayout<z_stream>.size)
        guard inflateInit2_(&stream, MAX_WBITS + 16, ZLIB_VERSION, size) == Z_OK else { return nil }
        defer { inflateEnd(&stream) }
        let capacity = 16 * 1024
        var buffer = [UInt8](repeating: 0, count: capacity)
        var output = Data()
        return try data.withUnsafeBytes { input -> Data? in
            guard let bytes = input.bindMemory(to: Bytef.self).baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer(mutating: bytes)
            stream.avail_in = available
            return try buffer.withUnsafeMutableBufferPointer { chunk -> Data? in
                guard let base = chunk.baseAddress else { return nil }
                while true {
                    try Task.checkCancellation()
                    stream.next_out = base
                    stream.avail_out = uInt(capacity)
                    let before = stream.avail_in
                    let status = inflate(&stream, Z_NO_FLUSH)
                    guard status == Z_OK || status == Z_STREAM_END else { return nil }
                    let produced = capacity - Int(stream.avail_out)
                    try SVGResourceBudget.charge(.inputBytes, produced)
                    // The lower-level XML parser also supports callers without a resource scope.
                    guard produced <= limit - data.count - output.count else { return nil }
                    output.append(base, count: produced)
                    if status == Z_STREAM_END { return stream.avail_in == 0 ? output : nil }
                    guard produced > 0 || before > stream.avail_in else { return nil }
                }
            }
        }
        #else
        return nil
        #endif
    }
}

extension Data {
    var isGzip: Bool { starts(with: [0x1f, 0x8b]) }
}
