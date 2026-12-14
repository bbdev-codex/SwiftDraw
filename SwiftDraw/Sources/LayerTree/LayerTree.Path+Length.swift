//
//  LayerTree.Path+Length.swift
//  SwiftDraw
//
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

import SwiftDrawDOM

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(ucrt)
import ucrt
#else
import Glibc
#endif

extension LayerTree.Path {

    /// Distances along a path (SVG 2 §9.5 "path length"), with the path flattened into short lines.
    /// A move does not add to the length; a close adds the line back to the start of its subpath.
    struct Measure {
        typealias Point = LayerTree.Point
        typealias Float = LayerTree.Float

        struct Line: Equatable {
            var start: Point
            var end: Point
            /// distance along the path to `start`
            var offset: Float
            var length: Float
        }

        private(set) var lines: [Line] = []
        // SwiftDraw fork change. The full path can exceed Float even when its
        // endpoints and each calibrated dash length fit into native coordinates.
        private(set) var measuredLength: Double = 0
        var length: Float { Float(measuredLength) }

        // SwiftDraw fork change. Text needs the flattened geometry, stroke calibration needs
        // only its length, and ordinary dashing needs only a conservative cost estimate.
        enum Purpose {
            case positions
            case lengthOnly
            case upperBound
        }

        private(set) var subpaths = 0
        private(set) var upperBound: Double = 0

        /// - Parameter flatness: the longest line a curve is split into, in user units
        init(_ path: LayerTree.Path, flatness: Float = 1, purpose: Purpose = .positions) {
            guard flatness > 0, flatness.isFinite, SVGResourceBudget.spend(path.segments.count) else { return }
            var current = Point(0, 0)
            var subpathStart = Point(0, 0)
            let retainingLines = purpose == .positions

            for (index, segment) in path.segments.enumerated() {
                if index.isMultiple(of: 1024), Task.isCancelled { return }
                switch segment {
                case .move(let p):
                    subpaths += 1
                    current = p
                    subpathStart = p
                case .line(let p):
                    let distance = current.distance(to: p)
                    upperBound += distance
                    append(from: current, to: p, distance: distance, retainingLines: retainingLines)
                    current = p
                case let .cubic(p, cp1, cp2):
                    let hull = current.distance(to: cp1) + cp1.distance(to: cp2) + cp2.distance(to: p)
                    upperBound += hull
                    if purpose == .upperBound {
                        measuredLength += hull
                        current = p
                        continue
                    }
                    guard hull.isFinite else { return }
                    // A minimum subdivision count keeps tiny curves accurate when scaled up.
                    let minimum: Double = retainingLines ? 1 : 16
                    let count = Int(min(max((hull / Double(flatness)).rounded(.up), minimum), 1024))
                    guard SVGResourceBudget.spend(count),
                        !retainingLines || SVGResourceBudget.consume(.pathSegments, count - 1)
                    else { return }
                    var previous = current
                    for i in 1...count {
                        let t = Float(i) / Float(count)
                        let next = i == count ? p : Self.point(on: current, cp1, cp2, p, at: t)
                        append(
                            from: previous,
                            to: next,
                            distance: previous.distance(to: next),
                            retainingLines: retainingLines
                        )
                        previous = next
                    }
                    current = p
                case .close:
                    let distance = current.distance(to: subpathStart)
                    upperBound += distance
                    append(from: current, to: subpathStart, distance: distance, retainingLines: retainingLines)
                    current = subpathStart
                }
            }
        }

        private mutating func append(from start: Point, to end: Point, distance: Double, retainingLines: Bool) {
            guard distance > 0, distance.isFinite else { return }
            if retainingLines, length.isFinite, Float(distance).isFinite {
                lines.append(Line(start: start, end: end, offset: length, length: Float(distance)))
            }
            measuredLength += distance
        }

        /// The point at a distance along the path and the angle of its direction there, in radians
        /// clockwise from the x-axis (y down). nil when the distance is off either end of the path.
        func position(at distance: Float) -> (point: Point, angle: Float)? {
            guard length.isFinite, distance >= 0, distance <= length, !lines.isEmpty else { return nil }

            // the first line that reaches the distance
            var low = 0
            var high = lines.count - 1
            while low < high {
                let mid = (low + high) / 2
                if lines[mid].offset + lines[mid].length < distance {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            let line = lines[low]
            let t = min(max((distance - line.offset) / line.length, 0), 1)
            let point = Point(
                line.start.x + (line.end.x - line.start.x) * t,
                line.start.y + (line.end.y - line.start.y) * t
            )
            let angle = atan2(line.end.y - line.start.y, line.end.x - line.start.x)
            return (point, angle)
        }

        static func point(on p0: Point, _ p1: Point, _ p2: Point, _ p3: Point, at t: Float) -> Point {
            let mt = 1 - t
            let a = mt * mt * mt
            let b = 3 * mt * mt * t
            let c = 3 * mt * t * t
            let d = t * t * t
            return Point(
                a * p0.x + b * p1.x + c * p2.x + d * p3.x,
                a * p0.y + b * p1.y + c * p2.y + d * p3.y
            )
        }
    }
}

private extension LayerTree.Point {
    // SwiftDraw fork change. A Float square can underflow a short segment to zero
    // or overflow a long one. Every finite Float difference and square fits in Double.
    func distance(to other: LayerTree.Point) -> Double {
        let dx = Double(other.x) - Double(x)
        let dy = Double(other.y) - Double(y)
        return (dx * dx + dy * dy).squareRoot()
    }
}

extension LayerTree.Shape {
    // SwiftDraw fork change. Native rectangles and ellipses are defined by their
    // dimensions. Forming x + width in Float can erase a small but visible shape
    // before the transform translates it back into the viewport.
    func dashMeasurement(calibrated: Bool) -> (length: Double, upperBound: Double, subpaths: Int) {
        let frame: LayerTree.Rect
        let rx: Double
        let ry: Double
        switch self {
        case .rect(let rect, let radii):
            frame = rect
            rx = min(Double(radii.width), Double(rect.width) / 2)
            ry = min(Double(radii.height), Double(rect.height) / 2)
        case .ellipse(let rect):
            frame = rect
            rx = Double(rect.width) / 2
            ry = Double(rect.height) / 2
        case .line, .polygon, .path:
            let measure = LayerTree.Path.Measure(path, purpose: calibrated ? .lengthOnly : .upperBound)
            return (measure.measuredLength, measure.upperBound, measure.subpaths)
        }

        // The enclosing rectangle bounds every rounded perimeter. Use this bound
        // for the resource charge, even when pathLength needs a closer estimate.
        let perimeter = 2 * (Double(frame.width) + Double(frame.height))
        guard calibrated, rx > 0, ry > 0, perimeter.isFinite else { return (perimeter, perimeter, 1) }
        // The four corners form one ellipse. Ramanujan's second approximation
        // avoids sampling the curves and depends only on the ratio of the axes.
        let ratio = (rx - ry) / (rx + ry)
        let h = ratio * ratio
        let arc = Double.pi * (rx + ry) * (1 + 3 * h / (10 + (4 - 3 * h).squareRoot()))
        let straight = perimeter - 4 * (rx + ry)
        return (straight + arc, perimeter, 1)
    }
}
