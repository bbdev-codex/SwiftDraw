//
//  AsyncSVGViewTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 18/7/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

// SwiftDraw fork change. Exercise asynchronous loading with isolated requests.

#if canImport(SwiftUI)
import Foundation
import SwiftDrawDOM
@testable import SwiftDraw
import Testing

struct AsyncSVGViewTests {

    @Test
    func phaseExposesSVGAndError() throws {
        let svg = try #require(SVG(xml: Self.validSVG))

        #expect(AsyncSVGPhase.empty.svg == nil)
        #expect(AsyncSVGPhase.empty.error == nil)

        let success = AsyncSVGPhase.success(svg)
        #expect(success.svg == svg)
        #expect(success.error == nil)

        let failure = AsyncSVGPhase.failure(URLError(.timedOut))
        #expect(failure.svg == nil)
        #expect((failure.error as? URLError)?.code == .timedOut)
    }

    private static func request(_ name: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://example.invalid/\(name).svg")!)
        request.setValue("SwiftDraw", forHTTPHeaderField: "X-Loader")
        return request
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SVGTestURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    @Test
    func loaderUsesURLRequestAndURLSession() async throws {
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }

        let loaded = try await AsyncSVGLoader.load(
            from: Self.request("image"),
            options: .hideUnsupportedFilters,
            session: session
        )

        #expect(loaded.size.width == 20)
        #expect(loaded.size.height == 10)
    }

    @Test(arguments: [false, true])
    @MainActor
    func parsingLeavesTheMainThreadAndKeepsTaskCancellation(_ cancel: Bool) async throws {
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        let offMain = Mutex<Bool?>(nil)
        let task = Task { @MainActor in
            // This synchronous parser callback observes the actual execution
            // context and can cancel the caller halfway through the document.
            try await LogSink.$diagnostics.withValue({ diagnostic in
                guard case .unsupportedElement = diagnostic else { return }
                offMain.withLock { $0 = !Thread.isMainThread }
                if cancel { withUnsafeCurrentTask { $0?.cancel() } }
            }) {
                try await AsyncSVGLoader.load(from: Self.request("diagnostic"), options: .default, session: session)
            }
        }
        if cancel {
            await #expect(throws: CancellationError.self) { try await task.value }
        } else {
            let loaded = try await task.value
            #expect(loaded.size.width == 20)
        }
        #expect(offMain.copy() == true)
    }

    @Test
    func remoteDocumentsUseTheUntrustedViewportLimit() async {
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        let error = SVG.LimitError(resource: .dimension, limit: SVG.Limits.untrusted.maxDimension)
        await #expect(throws: error) {
            try await AsyncSVGLoader.load(from: Self.request("wide"), options: .default, session: session)
        }
    }

    @Test
    func unknownContentLengthStillHasAnExactByteBoundary() async throws {
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        let request = Self.request("blocks")
        var limits = SVG.Limits.untrusted
        limits.maxInputBytes = SVGTestURLProtocol.blocks.count
        let accepted = try await AsyncSVGLoader.load(from: request, options: .default, session: session, limits: limits)
        #expect(accepted.title == "地球")
        limits.maxInputBytes -= 1
        let error = SVG.LimitError(resource: .inputBytes, limit: limits.maxInputBytes)
        await #expect(throws: error) {
            try await AsyncSVGLoader.load(from: request, options: .default, session: session, limits: limits)
        }
    }

    @Test
    func streamedResponsesRejectOversizedHeadersBeforeParsing() async {
        guard #available(iOS 15, macOS 12, tvOS 15, watchOS 8, *) else { return }
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        let error = SVG.LimitError(resource: .inputBytes, limit: SVG.Limits.untrusted.maxInputBytes)
        await #expect(throws: error) {
            try await AsyncSVGLoader.load(from: Self.request("advertised"), options: .default, session: session)
        }
    }

    @Test
    func loaderPreservesTransportErrors() async throws {
        let session = Self.makeSession()
        defer { session.invalidateAndCancel() }
        do {
            _ = try await AsyncSVGLoader.load(from: Self.request("timeout"), options: .default, session: session)
            Issue.record("Expected the custom transport to time out")
        } catch let error as URLError {
            #expect(error.code == .timedOut)
        }
    }

    @Test
    func loaderRejectsHTTPFailure() throws {
        let response = try #require(
            HTTPURLResponse(
                url: URL(string: "https://example.com/image.svg")!,
                statusCode: 404,
                httpVersion: nil,
                headerFields: nil
            )
        )

        do {
            try AsyncSVGLoader.validate(response)
            Issue.record("Expected an unsuccessful HTTP response to throw")
        } catch let error as URLError {
            #expect(error.code == .badServerResponse)
        }
    }

    @Test
    func loaderAcceptsSuccessfulHTTPResponse() throws {
        let response = try #require(
            HTTPURLResponse(
                url: URL(string: "https://example.com/image.svg")!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )
        )

        #expect(throws: Never.self) {
            try AsyncSVGLoader.validate(response)
        }
    }

    private static let validSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" width="20" height="10">
          <rect width="20" height="10" fill="red" />
        </svg>
        """
}

private final class SVGTestURLProtocol: URLProtocol, @unchecked Sendable {

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "example.invalid"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let statusCode = request.value(forHTTPHeaderField: "X-Loader") == "SwiftDraw" ? 200 : 400
        var headers = ["Content-Type": "image/svg+xml"]
        let data: Data
        switch url.lastPathComponent {
        case "diagnostic.svg":
            data = Data(#"<svg width="20" height="10"><unknown/><circle r="2"/></svg>"#.utf8)
        case "wide.svg":
            let width = SVG.Limits.untrusted.maxDimension + 1
            data = Data("<svg width='\(width)' height='10'><circle r='2'/></svg>".utf8)
        case "blocks.svg":
            data = Self.blocks
        case "advertised.svg":
            headers["Content-Length"] = "2147483647"
            data = Self.svgData
        case "timeout.svg":
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        default:
            data = Self.svgData
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static let blocks = Data(
        """
        <svg width="20" height="10">
          <!--\(String(repeating: "x", count: 65_536))-->
          <title>地球</title>
        </svg>
        """.utf8
    )

    private static let svgData = Data(
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="20" height="10">
          <rect width="20" height="10" fill="red" />
        </svg>
        """.utf8
    )
}
#endif
