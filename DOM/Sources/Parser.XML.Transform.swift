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
            transforms.append(transform)
            comma = scanner.scanStringIfPossible(",")
        }

        guard scanner.isEOF, !comma else {
            // expecting EOF
            throw Error.invalid
        }

        return transforms
    }

    private func parseTransform(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {

        if let t = try parseMatrix(&scanner) {
            return t
        } else if let t = try parseTranslate(&scanner) {
            return t
        } else if let t = try parseScale(&scanner) {
            return t
        } else if let t = try parseRotate(&scanner) {
            return t
        } else if let t = try parseSkewX(&scanner) {
            return t
        } else if let t = try parseSkewY(&scanner) {
            return t
        }
        return nil
    }

    private func coordinate(_ scanner: inout XMLParser.Scanner) throws -> Float {
        let value = try scanner.scanFloat()
        scanner.scanStringIfPossible("px")
        return value
    }

    private func angle(_ scanner: inout XMLParser.Scanner) throws -> Float {
        let value = try scanner.scanFloat()
        let degrees: Float
        if scanner.scanStringIfPossible("rad") {
            degrees = value * (180 / .pi)
        } else if scanner.scanStringIfPossible("turn") {
            degrees = value * 360
        } else if scanner.scanStringIfPossible("grad") {
            degrees = value * 0.9
        } else {
            scanner.scanStringIfPossible("deg")
            degrees = value
        }
        guard degrees.isFinite else { throw Error.invalid }
        return degrees
    }

    private func parseMatrix(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard scanner.scanStringIfPossible("matrix") else { return nil }
        try scanner.scanString("(")

        let a = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let b = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let c = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let d = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let e = try coordinate(&scanner)
        _ = try? scanner.scanString(",")
        let f = try coordinate(&scanner)
        _ = try scanner.scanString(")")

        return .matrix(a: a, b: b, c: c, d: d, e: e, f: f)
    }

    private func parseTranslate(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard scanner.scanStringIfPossible("translate") else { return nil }
        try scanner.scanString("(")

        let tx = try coordinate(&scanner)
        if scanner.scanStringIfPossible(")") {
            return .translate(tx: tx, ty: 0)
        }

        scanner.scanStringIfPossible(",")
        let ty = try coordinate(&scanner)
        try scanner.scanString(")")

        return .translate(tx: tx, ty: ty)
    }

    private func parseScale(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard scanner.scanStringIfPossible("scale") else { return nil }
        try scanner.scanString("(")

        let sx = try scanner.scanFloat()
        if scanner.scanStringIfPossible(")") {
            return .scale(sx: sx, sy: sx)
        }

        scanner.scanStringIfPossible(",")
        let sy = try scanner.scanFloat()
        try scanner.scanString(")")

        return .scale(sx: sx, sy: sy)
    }

    private func parseRotate(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard scanner.scanStringIfPossible("rotate") else { return nil }
        try scanner.scanString("(")

        let angle = try angle(&scanner)
        if scanner.scanStringIfPossible(")") {
            return .rotate(angle: angle)
        }

        scanner.scanStringIfPossible(",")
        let cx = try coordinate(&scanner)
        scanner.scanStringIfPossible(",")
        let cy = try coordinate(&scanner)
        try scanner.scanString(")")

        return .rotatePoint(angle: angle, cx: cx, cy: cy)
    }

    private func parseSkewX(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard scanner.scanStringIfPossible("skewX") else { return nil }
        try scanner.scanString("(")

        let angle = try angle(&scanner)
        _ = try scanner.scanString(")")
        return .skewX(angle: angle)
    }

    private func parseSkewY(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard scanner.scanStringIfPossible("skewY") else { return nil }
        try scanner.scanString("(")

        let angle = try angle(&scanner)
        _ = try scanner.scanString(")")
        return .skewY(angle: angle)
    }
}
