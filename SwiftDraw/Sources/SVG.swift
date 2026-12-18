//
//  SVG.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 24/5/17.
//  Copyright 2020 Simon Whitty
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

// SwiftDraw fork change. Honor loading options, content identity and viewport defaults.

import SwiftDrawDOM
public import Foundation

#if compiler(<6.2)
// #warning("SwiftDraw will soon remove support for Swift 6.1")
#endif

#if canImport(CoreGraphics)
import CoreGraphics

public struct SVG: Hashable, Sendable {
    public private(set) var size: CGSize

    /// The outer SVG's first title as plain text, up to 4,096 Unicode scalars.
    public private(set) var title: String?

    /// Static name from the root's aria-labelledby, aria-label or title, up to 4,096 Unicode scalars.
    public private(set) var accessibilityLabel: String?

    /// Description from aria-describedby, aria-description or desc, up to 4,096 Unicode scalars.
    public private(set) var accessibilityDescription: String?

    /// The drawing consists of grid-aligned shapes requesting crisp edges. When replaying a vector PDF of
    /// this drawing, you can turn off antialiasing for the page. Direct Core Graphics drawing
    /// already honors the hint per shape, including in mixed artwork.
    public let prefersCrispEdges: Bool

    // Array of commands that render the image
    // see: Renderer.swift
    var commands: [RendererCommand<CGTypes>]

    public init?(fileURL url: URL, options: SVG.Options = .default) {
        self.init(fileURL: url, options: options, defaultViewport: nil)
    }

    /// Loads a local file. Each load checks its bytes, even when the file's date and size have not changed.
    public init?(fileURL url: URL, options: Options = .default, defaultViewport: CGSize?) {
        do {
            let source = try SVGGCache.Source(fileURL: url, options: options, viewport: defaultViewport)
            if let svg = SVGGCache.shared.svg(fileURL: url, matching: source) {
                self = svg
                return
            }

            try self.init(parsing: source.data, options: options, defaultViewport: defaultViewport)
            SVGGCache.shared.setSVG(self, for: url, source: source)
        } catch {
            XMLParser.logParsingError(for: error, filename: url.lastPathComponent, parsing: nil)
            return nil
        }
    }

    public init?(named name: String, in bundle: Bundle = Bundle.main, options: Options = .default) {
        self.init(named: name, in: bundle, options: options, defaultViewport: nil)
    }

    public init?(
        named name: String,
        in bundle: Bundle = Bundle.main,
        options: Options = .default,
        defaultViewport: CGSize?
    ) {
        guard let url = bundle.url(forResource: name, withExtension: nil) else { return nil }
        self.init(fileURL: url, options: options, defaultViewport: defaultViewport)
    }

    public init?(xml: String, options: Options = .default) {
        self.init(xml: xml, options: options, defaultViewport: nil)
    }

    public init?(xml: String, options: Options = .default, defaultViewport: CGSize?) {
        guard let svg = try? SVG(parsingXML: xml, options: options, defaultViewport: defaultViewport) else {
            return nil
        }
        self = svg
    }

    public init?(data: Data, options: Options = .default) {
        self.init(data: data, options: options, defaultViewport: nil)
    }

    public init?(data: Data, options: Options = .default, defaultViewport: CGSize?) {
        guard let svg = try? SVG(parsing: data, options: options, defaultViewport: defaultViewport) else { return nil }
        self = svg
    }

    public struct Options: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static var hideUnsupportedFilters: Options { Options(rawValue: 1 << 0) }
        /// Draws elements that reference a `<filter>` without applying it, as SwiftDraw did before filters were rendered.
        /// Skips the offscreen filter layers, and takes precedence over `hideUnsupportedFilters`.
        public static var disableFilters: Options { Options(rawValue: 1 << 1) }
        /// SwiftDraw fork change. Select print CSS instead of screen CSS when loading this
        /// drawing and its embedded SVGs. PDF export preserves the option chosen at load time.
        public static var printMedia: Options { Options(rawValue: 1 << 2) }
        /// SwiftDraw fork change. Draw for a dark page: `prefers-color-scheme: dark` matches, and
        /// `light-dark()` gives its second colour, in this drawing and its embedded SVGs.
        public static var darkColorScheme: Options { Options(rawValue: 1 << 3) }

        public static var `default`: Options { [] }
    }
}

public extension SVG {

    func sized(_ s: CGSize) -> SVG {
        guard size != s else { return self }

        let sx = s.width / size.width
        let sy = s.height / size.height

        var copy = self
        copy.commands.insert(.scale(sx: sx, sy: sy), at: 0)
        copy.size = s
        return copy
    }

    func scaled(_ factor: CGFloat) -> SVG {
        scaled(x: factor, y: factor)
    }

    func scaled(x: CGFloat, y: CGFloat) -> SVG {
        var copy = self

        copy.commands.insert(.scale(sx: x, sy: y), at: 0)
        copy.size = CGSize(
            width: size.width * x,
            height: size.height * y
        )
        return copy
    }

    func translated(tx: CGFloat, ty: CGFloat) -> SVG {
        var copy = self
        copy.commands.insert(.translate(tx: tx, ty: ty), at: 0)
        return copy
    }

    func expanded(_ padding: CGFloat) -> SVG {
        expanded(top: padding, left: padding, bottom: padding, right: padding)
    }

    func expanded(
        top: CGFloat = 0,
        left: CGFloat = 0,
        bottom: CGFloat = 0,
        right: CGFloat = 0
    ) -> SVG {
        var copy = self
        copy.commands.insert(.translate(tx: left, ty: top), at: 0)
        copy.size.width += left + right
        copy.size.height += top + bottom
        return copy
    }
}

extension SVG {

    init(dom: DOM.SVG, options: Options) {
        self.size = CGSize(width: CGFloat(dom.width), height: CGFloat(dom.height))

        self.title = dom.title
        self.accessibilityLabel = dom.accessibilityLabel
        self.accessibilityDescription = dom.accessibilityDescription

        // To create the draw commands:
        // - XML is parsed into DOM.SVG
        // - DOM.SVG is converted into a LayerTree
        // - LayerTree is converted into RenderCommands
        // - RenderCommands are performed by Renderer (drawn to CGContext)
        let builder = LayerTree.Builder(svg: dom, filtersEnabled: !options.contains(.disableFilters))
        let layer = builder.makeDocumentLayer()
        let generator = LayerTree.CommandGenerator(
            provider: CGProvider(),
            size: LayerTree.Size(dom.width, dom.height),
            options: options
        )

        let optimizer = LayerTree.CommandOptimizer<CGTypes>()
        self.commands = optimizer.optimizeCommands(
            generator.renderCommands(for: layer, colorConverter: .default)
        )
        self.prefersCrispEdges = generator.prefersCrispEdges
    }
}

@available(*, unavailable, renamed: "SVG")
public enum Image {}

#else

public struct SVG: Sendable {
    public let size: CGSize
    public let title: String?
    public let accessibilityLabel: String?
    public let accessibilityDescription: String?

    init(dom: DOM.SVG, options: Options) {
        self.size = CGSize(width: CGFloat(dom.width), height: CGFloat(dom.height))
        self.title = dom.title
        self.accessibilityLabel = dom.accessibilityLabel
        self.accessibilityDescription = dom.accessibilityDescription
    }

    public struct Options: OptionSet {
        public let rawValue: Int
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static var hideUnsupportedFilters: Options { Options(rawValue: 1 << 0) }
        /// Draws elements that reference a `<filter>` without applying it, as SwiftDraw did before filters were rendered.
        /// Skips the offscreen filter layers, and takes precedence over `hideUnsupportedFilters`.
        public static var disableFilters: Options { Options(rawValue: 1 << 1) }
        /// SwiftDraw fork change. Select print CSS instead of screen CSS when loading this
        /// drawing and its embedded SVGs. PDF export preserves the option chosen at load time.
        public static var printMedia: Options { Options(rawValue: 1 << 2) }
        /// SwiftDraw fork change. Draw for a dark page: `prefers-color-scheme: dark` matches, and
        /// `light-dark()` gives its second colour, in this drawing and its embedded SVGs.
        public static var darkColorScheme: Options { Options(rawValue: 1 << 3) }

        public static var `default`: Options { [] }
    }
}

public extension SVG {

    func pngData(size: CGSize? = nil, scale: CGFloat = 1) -> Data? {
        return nil
    }

    func jpegData(size: CGSize? = nil, scale: CGFloat = 1, compressionQuality quality: CGFloat = 1) -> Data? {
        return nil
    }

    func pdfData(size: CGSize? = nil) -> Data? {
        return nil
    }

    static func pdfData(fileURL url: URL, size: CGSize? = nil) throws -> Data {
        throw DOM.Error.missing("not implemented")
    }

    func sized(_ s: CGSize) -> SVG { self }

    func scaled(_ factor: CGFloat) -> SVG { self }

    func scaled(x: CGFloat, y: CGFloat) -> SVG { self }

    func translated(tx: CGFloat, ty: CGFloat) -> SVG { self }

    func expanded(_ padding: CGFloat) -> SVG { self }

    func expanded(
        top: CGFloat = 0,
        left: CGFloat = 0,
        bottom: CGFloat = 0,
        right: CGFloat = 0
    ) -> SVG { self }
}
#endif

public extension SVG {

    mutating func size(_ s: CGSize) {
        self = sized(s)
    }

    mutating func scale(_ factor: CGFloat) {
        self = scaled(factor)
    }

    mutating func scale(x: CGFloat, y: CGFloat) {
        self = scaled(x: x, y: y)
    }

    mutating func translate(tx: CGFloat, ty: CGFloat) {
        self = translated(tx: tx, ty: ty)
    }

    mutating func expand(_ padding: CGFloat) {
        self = expanded(padding)
    }

    mutating func expand(
        top: CGFloat = 0,
        left: CGFloat = 0,
        bottom: CGFloat = 0,
        right: CGFloat = 0
    ) {
        self = expanded(top: top, left: left, bottom: bottom, right: right)
    }
}
