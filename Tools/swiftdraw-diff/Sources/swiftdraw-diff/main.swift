// SwiftDraw fork change. Dispatch the extra comparison modes.
import Foundation
import SwiftDrawDiffCore

setvbuf(stdout, nil, _IOLBF, 0)

let options: Options
do {
    options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("swiftdraw-diff: \(error)\n\n\(Options.usage)\n".utf8))
    exit(2)
}

do {
    switch options.command {
    case .report: exit(try await Reporter(session: Session.start(options)).run())
    case .compare: exit(try await Comparer(session: Session.start(options)).run())
    case .check: exit(try checkRegions(manifest: options.inputs[0], directory: options.inputs[1]))
    case .checkPNG:
        exit(try checkPNGs(manifest: options.inputs[0], directory: options.inputs[1], scale: options.scale))
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(2)
}
