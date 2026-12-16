// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

#if canImport(CoreGraphics)
public import Foundation
import SwiftDrawDOM

public extension SVG {
    /// A nonfatal issue reported during a single load. Messages may include source text.
    /// Use only the case when logging untrusted input.
    enum Diagnostic: Equatable, Sendable {
        case information(String)
        case warning(String)
        case error(String)
        case missingContent(String)
        case unsupportedElement(name: String, line: Int?, column: Int?)
        case invalidElement(name: String, line: Int?, column: Int?)

        init(_ issue: SVGDiagnostic) {
            switch issue {
            case .information(let message): self = .information(message)
            case .warning(let message): self = .warning(message)
            case .error(let message): self = .error(message)
            case .missingContent(let message): self = .missingContent(message)
            case .unsupportedElement(let name, let line, let column):
                self = .unsupportedElement(name: name, line: line, column: column)
            case .invalidElement(let name, let line, let column):
                self = .invalidElement(name: name, line: line, column: column)
            }
        }
    }

    /// Decode failures without any source text. Checked loads can also throw LimitError or CancellationError.
    enum ParseError: Error, Equatable, Sendable {
        case invalidViewport
        case unresolvedSize
        case invalidDocument(line: Int?, column: Int?)
    }

    /// Reads a local regular file under the supplied input limit. Checked loads bypass the
    /// shared file cache so that each caller's limits and diagnostics are always applied.
    init(
        parsingFileAt url: URL,
        options: Options = .default,
        defaultViewport: CGSize? = nil,
        limits: Limits = .default,
        diagnostics: (@Sendable (Diagnostic) -> Void)? = nil
    ) throws {
        let data = try SVGExecution.run(limits: limits) {
            try SVGLocalFile.contents(of: url)
        }
        try self.init(
            parsing: data,
            options: options,
            defaultViewport: defaultViewport,
            limits: limits,
            diagnostics: diagnostics
        )
    }

    /// Check the UTF-8 length before allocating the XML input buffer.
    init(
        parsingXML xml: String,
        options: Options = .default,
        defaultViewport: CGSize? = nil,
        limits: Limits = .default,
        diagnostics: (@Sendable (Diagnostic) -> Void)? = nil
    ) throws {
        try SVGExecution.run(limits: limits) {
            try SVGExecution.checkInputSize(xml.utf8.count)
        }
        try self.init(
            parsing: Data(xml.utf8),
            options: options,
            defaultViewport: defaultViewport,
            limits: limits,
            diagnostics: diagnostics
        )
    }

    /// Decodes SVG without consulting a shared cache. Percentages use the supplied viewport, if any.
    /// A viewport also supplies missing dimensions when there is no intrinsic size or viewBox.
    /// Pass diagnostics to observe recoverable issues locally, overriding the global Log handler during this load.
    init(
        parsing data: Data,
        options: Options = .default,
        defaultViewport: CGSize? = nil,
        limits: Limits = .default,
        diagnostics: (@Sendable (Diagnostic) -> Void)? = nil
    ) throws {
        let handler: (@Sendable (SVGDiagnostic) -> Void)?
        if let diagnostics {
            handler = { diagnostics(Diagnostic($0)) }
        } else {
            handler = LogSink.diagnostics
        }
        self = try LogSink.$diagnostics.withValue(handler) {
            try SVGExecution.parsing(limits: limits) {
                let viewport = try defaultViewport.map { size in
                    let w = DOM.Coordinate(size.width)
                    let h = DOM.Coordinate(size.height)
                    guard w > 0, h > 0, w.isFinite, h.isFinite else { throw ParseError.invalidViewport }
                    return SwiftDrawDOM.XMLParser.Viewport(width: w, height: h)
                }
                do {
                    let medium: DOM.StyleSheet.Medium = options.contains(.printMedia) ? .print : .screen
                    return try DOM.StyleSheet.$medium.withValue(medium) {
                        let dom = try DOM.SVG.parse(data: data, defaultViewport: viewport)
                        try SVGExecution.check()
                        return SVG(dom: dom, options: options)
                    }
                } catch let failure as SwiftDrawDOM.XMLParser.Error {
                    switch failure {
                    case .unresolvableDimension:
                        throw ParseError.unresolvedSize
                    case .invalidDocument(_, _, let line, let column):
                        throw ParseError.invalidDocument(line: line, column: column)
                    default:
                        throw ParseError.invalidDocument(line: nil, column: nil)
                    }
                } catch let error as LimitError {
                    throw error
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw ParseError.invalidDocument(line: nil, column: nil)
                }
            }
        }
    }
}
#endif
