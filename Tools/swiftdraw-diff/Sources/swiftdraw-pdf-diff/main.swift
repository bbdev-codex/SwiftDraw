// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments == ["--help"] { print(PDFCommand.usage); exit(0) }
    exit(try PDFCommand(arguments: arguments).run())
} catch {
    FileHandle.standardError.write(Data("swiftdraw-pdf-diff: \(error)\n".utf8))
    exit(2)
}
