// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.
// Local Apple-platform file handling extracted from the fork's SVGCache.Source.

import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#endif

/// Read only a local regular file. Check its length before allocating and check again as
/// it is read. The authoritative input charge occurs once, when the parser consumes the data.
package enum SVGLocalFile {
    package static func contents(of url: URL) throws -> Data {
        try SVGResourceBudget.check()
        guard url.isFileURL, ["", "localhost"].contains(url.host?.lowercased() ?? ""),
            url.user == nil, url.password == nil, url.port == nil
        else { throw CocoaError(.fileReadUnsupportedScheme) }

        let chunkSize = 64 * 1024
        var data = Data()
        #if canImport(Darwin) || canImport(Android) || canImport(Glibc)
        // Check the open descriptor itself. A replacement with a pipe must not wait for a writer.
        let fd = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        }
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        defer { _ = close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let size = Int(clamping: info.st_size)
        try SVGResourceBudget.checkInputSize(size)
        var buffer = [UInt8](repeating: 0, count: min(max(1, size), chunkSize))
        while true {
            try Task.checkCancellation()
            let count = read(fd, &buffer, buffer.count)
            if count == 0 { break }
            if count == -1 && errno == EINTR { continue }
            guard count > 0 else { throw CocoaError(.fileReadUnknown) }
            try SVGResourceBudget.checkInputSize(data.count, appending: count)
            data.append(buffer, count: count)
        }
        #else
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
        if let size = values.fileSize { try SVGResourceBudget.checkInputSize(size) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        while let chunk = try file.read(upToCount: chunkSize), !chunk.isEmpty {
            try SVGResourceBudget.checkInputSize(data.count, appending: chunk.count)
            data.append(chunk)
        }
        #endif
        return data
    }
}
