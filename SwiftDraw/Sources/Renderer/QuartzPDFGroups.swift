// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics) && canImport(zlib)
import CoreGraphics
import Foundation
import zlib

/// Quartz inserts the legacy Generic RGB profile into otherwise sRGB transparency groups on
/// Apple platforms. Its gamut clips saturated colours before the layer is composited. A blue shape can
/// become #002bff. Setting an output intent leaves the group profile unchanged.
///
/// Recognize only the classic cross-reference table and isolated form dictionary written by
/// our own CGPDFContext. No object scanning inside content streams. Only change an ICCBased
/// group whose profile is byte-for-byte the system Generic RGB profile. A different Quartz
/// encoding, an explicit colour space or a missing profile leaves the corresponding bytes alone.
enum QuartzPDFGroups {
    // The public C constant kCGColorSpaceGenericRGB has no imported Swift spelling.
    // Use the registered name to obtain the local profile for comparison only.
    private static let generic = CGColorSpace(name: "kCGColorSpaceGenericRGB" as CFString)?.copyICCData() as Data?
    private static let marker = Data("/Group << /S /Transparency /CS ".utf8)
    private static let replacement = Data("/Group<</S/Transparency/CS/DeviceRGB/I true/K false>>".utf8)

    static func preserveRGB(in data: inout Data) throws {
        guard data.startIndex == 0, data.count > 32, data.range(of: marker) != nil,
            let generic, !generic.isEmpty,
            let start = data.range(
                of: Data("startxref\n".utf8),
                options: .backwards,
                in: max(0, data.count - 96)..<data.count
            )
        else { return }

        var tail = Cursor(offset: start.upperBound)
        guard let table = tail.number(data), table < start.lowerBound, tail.accept("\n%%EOF", data) else { return }
        var header = Cursor(offset: table)
        guard header.accept("xref\n0 ", data), let count = header.number(data), header.accept("\n", data),
            count > 1, count <= (start.lowerBound - header.offset) / 20
        else { return }

        // Every entry of a classic PDF cross-reference table is exactly 20 bytes.
        let entries = header.offset
        var cachedSpace: Int?
        for index in 1..<count {
            if index.isMultiple(of: 256) { try Task.checkCancellation() }
            guard var form = object(index, entries: entries, count: count, data: data),
                form.accept("<< /Type /XObject /Subtype /Form ", data)
            else { continue }
            let span = form.offset..<(form.offset + min(512, data.count - form.offset))
            guard let dictionaryEnd = data.range(of: Data(">>".utf8), in: span)?.upperBound,
                let group = data.range(of: marker, in: span.lowerBound..<dictionaryEnd)
            else { continue }
            var ref = Cursor(offset: group.upperBound)
            guard let space = ref.number(data), ref.accept(" 0 R /I true /K false >>", data),
                ref.offset == dictionaryEnd,
                cachedSpace == space
                    || isGenericRGB(space, entries: entries, count: count, data: data, profile: generic)
            else { continue }
            cachedSpace = space
            // A smaller dictionary with space padding preserves object offsets and stream lengths.
            let end = group.lowerBound + replacement.count
            guard end <= dictionaryEnd else { continue }
            data.replaceSubrange(group.lowerBound..<end, with: replacement)
            for position in end..<dictionaryEnd { data[position] = 32 }
        }
    }

    private static func object(_ id: Int, entries: Int, count: Int, data: Data) -> Cursor? {
        guard id > 0, id < count else { return nil }
        var entry = Cursor(offset: entries + 20 * id)
        guard let location = entry.number(data), location < entries, entry.accept(" 00000 n ", data) else { return nil }
        var object = Cursor(offset: location)
        guard object.number(data) == id, object.accept(" 0 obj\n", data) else { return nil }
        return object
    }

    private static func isGenericRGB(_ id: Int, entries: Int, count: Int, data: Data, profile: Data) -> Bool {
        guard var cs = object(id, entries: entries, count: count, data: data),
            cs.accept("[ /ICCBased ", data), let reference = cs.number(data), cs.accept(" 0 R ]", data),
            var stream = object(reference, entries: entries, count: count, data: data),
            stream.accept("<< /N 3 /Alternate /DeviceRGB /Length ", data), let length = stream.number(data),
            stream.accept(" /Filter /FlateDecode >>\nstream\n", data),
            length > 0, length <= profile.count * 2, length <= data.count - stream.offset
        else { return false }
        // Bound decompression by the known profile's size, independent of PDF metadata.
        var output = [UInt8](repeating: 0, count: profile.count)
        var written = uLongf(output.count)
        let status = data.withUnsafeBytes { buffer -> Int32 in
            guard let bytes = buffer.bindMemory(to: UInt8.self).baseAddress else { return Z_DATA_ERROR }
            return uncompress(&output, &written, bytes.advanced(by: stream.offset), uLong(length))
        }
        return status == Z_OK && written == profile.count && profile.elementsEqual(output)
    }

    private struct Cursor {
        var offset: Int

        mutating func accept(_ token: String, _ data: Data) -> Bool {
            guard data[offset...].starts(with: token.utf8) else { return false }
            offset += token.utf8.count
            return true
        }

        mutating func number(_ data: Data) -> Int? {
            let start = offset
            var value = 0
            while offset < data.count, (48...57).contains(data[offset]) {
                guard offset - start < 10, value <= (Int.max - 9) / 10 else { return nil }
                value = value * 10 + Int(data[offset] - 48)
                offset += 1
            }
            return start == offset ? nil : value
        }
    }
}
#endif
