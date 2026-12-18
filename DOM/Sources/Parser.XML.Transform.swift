//
//  Parser.XML.Transform.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 31/12/16.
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

import Foundation

package extension XMLParser {

    func parseTransform(_ data: String) throws -> [DOM.Transform] {

        // SwiftDraw fork change. SVG 1.1 §7.6 permits whitespace before the opening
        // parenthesis and commas between transforms. Read units only after their numeric values.
        var scanner = XMLParser.Scanner(text: data)
        var comma = false
        var transforms = [DOM.Transform]()

        while let transform = try parseTransform(&scanner) {
            // SwiftDraw fork change. Avoid building an unbounded array from a single transform attribute.
            try SVGResourceBudget.charge(.work, 32)
            transforms += transform
            comma = scanner.scanStringIfPossible(",")
        }

        guard scanner.isEOF, !comma else {
            // expecting EOF
            throw Error.invalid
        }

        return transforms
    }

    // SwiftDraw fork change. One reader for the functions of SVG 1.1 §7.6 and CSS Transforms 1 and 2. A picture
    // is seen from the front and without perspective, so the x and y parts of the spatial functions remain.
    private func parseTransform(_ scanner: inout XMLParser.Scanner) throws -> [DOM.Transform]? {
        guard let name = try? scanner.scanString(matchingAny: .alphanumerics) else { return nil }
        try scanner.scanString("(")
        let values = try parseArguments(&scanner)

        switch (name.lowercased(), values.count) {
        case ("matrix", 6):
            let m = try values.prefix(4).map { try $0.number } + values.suffix(2).map { try $0.length }
            return [.matrix(a: m[0], b: m[1], c: m[2], d: m[3], e: m[4], f: m[5])]
        case ("matrix3d", 16):
            let m = try values.map { try $0.number }
            guard m[3] == 0, m[7] == 0, m[15] == 1 else { throw Error.invalid }
            return [.matrix(a: m[0], b: m[1], c: m[4], d: m[5], e: m[12], f: m[13])]
        case ("perspective", 1), ("translatez", 1), ("scalez", 1):
            return []

        case ("translate", 1), ("translatex", 1): return try translate(values[0], nil)
        case ("translate", 2), ("translate3d", 3): return try translate(values[0], values[1])
        case ("translatey", 1): return try translate(nil, values[0])

        case ("scale", 1): return [.scale(sx: try values[0].factor, sy: try values[0].factor)]
        case ("scale", 2), ("scale3d", 3): return [.scale(sx: try values[0].factor, sy: try values[1].factor)]
        case ("scalex", 1): return [.scale(sx: try values[0].factor, sy: 1)]
        case ("scaley", 1): return [.scale(sx: 1, sy: try values[0].factor)]

        case ("rotate", 1), ("rotatez", 1): return [.rotate(angle: try values[0].angle)]
        case ("rotate", 3):
            return [.rotatePoint(angle: try values[0].angle, cx: try values[1].length, cy: try values[2].length)]
        case ("rotatex", 1): return [.scale(sx: 1, sy: cos(try values[0].angle * .pi / 180))]
        case ("rotatey", 1): return [.scale(sx: cos(try values[0].angle * .pi / 180), sy: 1)]
        case ("rotate3d", 4):
            let axis = try values.prefix(3).map { try $0.number }
            return [try rotate(axis: axis, angle: values[3].angle)]

        case ("skew", 1), ("skewx", 1): return [.skewX(angle: try values[0].angle)]
        case ("skew", 2):
            let x = tan(try values[0].angle * .pi / 180), y = tan(try values[1].angle * .pi / 180)
            return [.matrix(a: 1, b: y, c: x, d: 1, e: 0, f: 0)]
        case ("skewy", 1): return [.skewY(angle: try values[0].angle)]
        default: throw Error.invalid
        }
    }

    private enum TransformArgument {
        case number(DOM.Float)
        case length(DOM.Float)
        /// of the reference box, or for a scale of its natural size
        case fraction(DOM.Float)
        case angle(DOM.Float)

        var number: DOM.Float {
            get throws {
                guard case .number(let value) = self else { throw Error.invalid }
                return value
            }
        }

        var length: DOM.Float {
            get throws {
                if case .length(let value) = self { return value }
                return try number
            }
        }

        var angle: DOM.Float {
            get throws {
                if case .angle(let value) = self { return value }
                return try number
            }
        }

        var factor: DOM.Float {
            get throws {
                if case .fraction(let value) = self { return value }
                return try number
            }
        }
    }

    /// Numbers with an optional unit and comma, up to the closing parenthesis
    private func parseArguments(_ scanner: inout XMLParser.Scanner) throws -> [TransformArgument] {
        var values = [TransformArgument]()
        repeat {
            guard values.count < 16 else { throw Error.invalid }
            if !values.isEmpty { scanner.scanStringIfPossible(",") }
            let value = try scanner.scanFloat()
            let argument: TransformArgument
            if scanner.scanStringIfPossible("deg") {
                argument = .angle(value)
            } else if scanner.scanStringIfPossible("rad") {
                argument = .angle(value * (180 / .pi))
            } else if scanner.scanStringIfPossible("turn") {
                argument = .angle(value * 360)
            } else if scanner.scanStringIfPossible("grad") {
                argument = .angle(value * 0.9)
            } else if scanner.scanStringIfPossible("%") {
                argument = .fraction(value / 100)
            } else if let unit = scanner.scanUnit() {
                guard unit != .em, unit != .ex else { throw Error.invalid }
                argument = .length(DOM.Float(Double(value).apply(unit: unit)))
            } else {
                argument = .number(value)
            }
            switch argument {
            case .number(let value), .length(let value), .fraction(let value), .angle(let value):
                guard value.isFinite else { throw Error.invalid }
            }
            values.append(argument)
        } while !scanner.scanStringIfPossible(")")
        return values
    }

    private func translate(_ x: TransformArgument?, _ y: TransformArgument?) throws -> [DOM.Transform] {
        func split(_ value: TransformArgument?) throws -> (length: DOM.Float, fraction: DOM.Float) {
            if case .fraction(let fraction)? = value { return (0, fraction) }
            return (try value?.length ?? 0, 0)
        }
        let x = try split(x), y = try split(y)
        let box = DOM.Transform.translateBox(x: x.fraction, y: y.fraction)
        guard x.fraction != 0 || y.fraction != 0 else { return [.translate(tx: x.length, ty: y.length)] }
        return x.length == 0 && y.length == 0 ? [box] : [.translate(tx: x.length, ty: y.length), box]
    }

    /// The front view of a rotation around an axis (CSS Transforms 2 §12.1)
    private func rotate(axis: [DOM.Float], angle: DOM.Float) throws -> DOM.Transform {
        let length = sqrt(axis.reduce(0) { $0 + $1 * $1 })
        guard length.isFinite else { throw Error.invalid }
        guard length > 0 else { return .rotate(angle: 0) }
        let x = axis[0] / length, y = axis[1] / length
        let cosine = cos(angle * .pi / 180)
        let zSine = axis[2] / length * sin(angle * .pi / 180)
        let xy = x * y * (1 - cosine)
        let a = x * x * (1 - cosine) + cosine, d = y * y * (1 - cosine) + cosine
        return .matrix(a: a, b: xy + zSine, c: xy - zSine, d: d, e: 0, f: 0)
    }
}
