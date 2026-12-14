// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import SwiftDrawDOM

extension LayerTree.Shape {
    /// SVG 2 §13.5.3 and §9.5.3. A point subpath with no direction gets a horizontal tangent.
    /// Some renderers use a diagonal for zero-length square caps. An explicit horizontal segment
    /// of exactly the stroke width with butt caps gives the required square in user space.
    func separatingPointCaps(width: LayerTree.Float) -> (body: LayerTree.Shape?, caps: LayerTree.Shape)? {
        switch self {
        case .rect, .ellipse:
            return nil
        case .line(let points), .polygon(let points):
            guard points.count > 1, let first = points.first,
                SVGResourceBudget.spend(points.count), points.allSatisfy({ $0 == first })
            else { return nil }
            return (nil, .line(between: [.init(first.x - width / 2, first.y), .init(first.x + width / 2, first.y)]))
        case .path:
            break
        }

        let segments = path.segments
        guard SVGResourceBudget.spend(segments.count) else { return nil }
        let caps = LayerTree.Path()
        var remaining = [LayerTree.Path.Segment]()
        var keptFrom = 0
        var start = 0
        var origin: LayerTree.Point?
        var isPoint = true

        func finish(at end: Int) {
            // A moveto without any following drawing command has no cap.
            guard let origin, isPoint, end > start + 1 else { return }
            remaining.append(contentsOf: segments[keptFrom..<start])
            keptFrom = end
            caps.move(to: .init(origin.x - width / 2, origin.y))
            caps.line(to: .init(origin.x + width / 2, origin.y))
        }

        for (index, segment) in segments.enumerated() {
            switch segment {
            case .move(let point):
                finish(at: index)
                start = index
                origin = point
                isPoint = true
            case .line(let point):
                isPoint = isPoint && point == origin
            case let .cubic(point, first, second):
                isPoint = isPoint && point == origin && first == origin && second == origin
            case .close:
                break
            }
        }
        finish(at: segments.count)
        guard !caps.segments.isEmpty else { return nil }
        remaining.append(contentsOf: segments[keptFrom...])
        let body: LayerTree.Shape? = remaining.isEmpty ? nil : .path(LayerTree.Path(remaining))
        return (body, .path(caps))
    }
}

extension LayerTree.StrokeAttributes {
    /// Reapply alpha to the entire stroke so overlapping subpaths are painted once.
    mutating func extractStrokeOpacity() -> LayerTree.Float {
        switch color {
        case let .color(.rgba(r, g, b, a, space)):
            color = .color(.rgba(r: r, g: g, b: b, a: 1, space: space))
            return a
        case let .color(.gray(white, a)):
            color = .color(.gray(white: white, a: 1))
            return a
        default:
            let alpha = opacity
            opacity = 1
            return alpha
        }
    }

    /// Each subpath restarts the dash pattern. A leading zero dash still draws its cap.
    var paintsSubpathStart: Bool {
        guard !dashArray.isEmpty else { return true }
        let period = dashArray.reduce(0.0) { $0 + Double($1) }
        guard period > 0 else { return true }
        var phase = Double(dashOffset).truncatingRemainder(dividingBy: period)
        if phase < 0 { phase += period }
        for (index, length) in dashArray.enumerated() {
            if phase <= Double(length), index.isMultiple(of: 2) { return true }
            if phase < Double(length) { return false }
            phase -= Double(length)
        }
        return true
    }
}

extension LayerTree.CommandGenerator {
    func renderPointCaps(
        _ split: (body: LayerTree.Shape?, caps: LayerTree.Shape),
        stroke: LayerTree.StrokeAttributes,
        bounds: LayerTree.Rect?,
        colorConverter: any ColorConverter
    ) -> [RendererCommand<P.Types>] {
        var commands = [RendererCommand<P.Types>]()
        var adjusted = stroke
        adjusted.boundingBox = bounds
        let paintsCaps = stroke.paintsSubpathStart
        let opacity = split.body != nil && paintsCaps ? adjusted.extractStrokeOpacity() : 1
        if opacity < 1 {
            commands.append(.pushState)
            commands += renderCommands(forOpacity: opacity)
        }
        let noFill = LayerTree.FillAttributes(color: .none, rule: .nonzero)
        if let body = split.body {
            commands += renderCommands(for: body, stroke: adjusted, fill: noFill, colorConverter: colorConverter)
        }
        if paintsCaps {
            adjusted.cap = .butt
            adjusted.dashArray = []
            adjusted.dashOffset = 0
            commands += renderCommands(for: split.caps, stroke: adjusted, fill: noFill, colorConverter: colorConverter)
        }
        if opacity < 1 {
            commands += [.popTransparencyLayer, .popState]
        }
        return commands
    }
}
