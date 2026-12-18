// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation

/// The functions of CSS Color 4 and 5: `rgb()`, `hsl()`, `hwb()`, `lab()`, `lch()`, `oklab()`, `oklch()`,
/// `color()`, `color-mix()` and `light-dark()`.
extension XMLParser {

    /// nil when the value is not a colour function. Relative colours (`rgb(from …)`), `currentColor` inside
    /// `color-mix()` and the predefined spaces not in `ColorSpace` are invalid, so the declaration is dropped.
    func parseColorFunction(_ data: String, depth: Int = 0) throws -> DOM.Color? {
        let text = data.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = text.firstIndex(of: "(") else { return nil }
        let name = text[..<open].trimmingCharacters(in: .whitespaces).lowercased()
        guard let function = ColorFunction(rawValue: name) else { return nil }
        guard text.last == ")", depth < 16 else { throw Error.invalid }
        let body = text[text.index(after: open)...].dropLast()

        switch function {
        case .lightDark:
            // both colours have to be valid (CSS Color 5 §5)
            let colors = try splitColors(body, count: 2).map { try parseNestedColor($0, depth: depth) }
            return DOM.StyleSheet.colorScheme == .light ? colors[0] : colors[1]
        case .colorMix:
            return try parseColorMix(splitColors(body, count: 3), depth: depth)
        case .color:
            return try parsePredefinedColor(body)
        case .rgb, .rgba:
            return try parseRGB(ColorArguments(body))
        case .hsl, .hsla, .hwb, .lab, .lch, .oklab, .oklch:
            guard let space = function.space else { throw Error.invalid }
            let arguments = try ColorArguments(body)
            // only `rgb()` and `hsl()` have the older comma syntax, which needs percentages
            if arguments.isLegacy {
                guard space == .hsl, arguments.channels.dropFirst().allSatisfy(\.isPercentage) else {
                    throw Error.invalid
                }
            }
            return try space.color(arguments.values(in: space), alpha: arguments.alpha)
        }
    }

    private enum ColorFunction: String {
        case rgb, rgba, hsl, hsla, hwb, lab, lch, oklab, oklch, color
        case colorMix = "color-mix"
        case lightDark = "light-dark"

        var space: ColorSpace? {
            self == .hsla ? .hsl : ColorSpace(rawValue: rawValue)
        }
    }

    private func splitColors(_ text: Substring, count: Int) throws -> [String] {
        let parts = DOM.StyleSheet.ComplexSelector.splitTopLevel(String(text), separator: ",")
        guard parts.count == count else { throw Error.invalid }
        return parts
    }

    private func parseNestedColor(_ text: String, depth: Int) throws -> DOM.Color {
        try parseColorFunction(text, depth: depth + 1) ?? parseFill(text).getColor()
    }

    /// Red, green and blue are numbers from 0 to 255 or percentages. The comma syntax cannot mix them.
    private func parseRGB(_ arguments: ColorArguments) throws -> DOM.Color {
        let channels = arguments.channels
        let percentages = channels.filter(\.isPercentage).count
        guard !arguments.isLegacy || percentages == 0 || percentages == 3 else { throw Error.invalid }
        let alpha = DOM.Float(arguments.alpha)
        let levels = try channels.map { min(max(try $0.value(percent: 2.55), 0), 255) }
        if percentages == 0, levels.allSatisfy({ $0 == $0.rounded() }) {
            return .rgbi(UInt8(levels[0]), UInt8(levels[1]), UInt8(levels[2]), alpha)
        }
        let values = try channels.map {
            $0.isPercentage
                ? DOM.Float(min(max(try $0.value(percent: 1), 0), 100) / 100)
                : DOM.Float(min(max(try $0.value(percent: 0), 0), 255)) / 255
        }
        return .rgbf(values[0], values[1], values[2], alpha)
    }

    /// `color(<space> c1 c2 c3 [/ alpha])`. Commas are also accepted, as this library writes them.
    private func parsePredefinedColor(_ text: Substring) throws -> DOM.Color {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let end = text.firstIndex(where: \.isWhitespace),
            let space = ColorSpace(rawValue: text[..<end].lowercased()), space.isPredefined
        else { throw Error.invalid }
        let arguments = try ColorArguments(text[end...])
        let values = try arguments.values(in: space)
        if space == .displayP3 {
            let values = values.map { DOM.Float(min(max($0, 0), 1)) }
            return .p3(values[0], values[1], values[2], DOM.Float(arguments.alpha))
        }
        return space.color(values, alpha: arguments.alpha)
    }

    /// `color-mix(in <space> [<hue> hue], <color> <percentage>?, <color> <percentage>?)` (CSS Color 5 §3)
    private func parseColorMix(_ parts: [String], depth: Int) throws -> DOM.Color {
        let method = parts[0].lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard method.count == 2 || method.count == 4, method[0] == "in", let space = ColorSpace(rawValue: method[1])
        else { throw Error.invalid }
        var hue = HueInterpolation.shorter
        if method.count == 4 {
            guard method[3] == "hue", space.hueIndex != nil, let named = HueInterpolation(rawValue: method[2]) else {
                throw Error.invalid
            }
            hue = named
        }

        let first = try parseMixedColor(parts[1], depth: depth)
        let second = try parseMixedColor(parts[2], depth: depth)
        let shares: (Double, Double) =
            switch (first.share, second.share) {
            case (nil, nil): (50, 50)
            case (let share?, nil): (share, 100 - share)
            case (nil, let share?): (100 - share, share)
            case (let a?, let b?): (a, b)
            }
        let total = shares.0 + shares.1
        guard total > 0 else { throw Error.invalid }
        return try space.mix(
            first.color,
            second.color,
            share: shares.1 / total,
            alpha: min(total / 100, 1),
            hue: hue
        )
    }

    private func parseMixedColor(_ text: String, depth: Int) throws -> (color: DOM.Color, share: Double?) {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var share: Double?
        func takeShare(_ word: Substring) -> Bool {
            guard word.last == "%", let value = Double(word.dropLast()), (0...100).contains(value) else { return false }
            share = value
            return true
        }
        // the percentage can be on either side of the colour
        if let space = text.lastIndex(where: \.isWhitespace), takeShare(text[text.index(after: space)...]) {
            text = text[..<space].trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let space = text.firstIndex(where: \.isWhitespace), takeShare(text[..<space]) {
            text = text[space...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (try parseNestedColor(text, depth: depth), share)
    }
}

// MARK: - Arguments

private struct ColorArguments {

    var channels = [Channel]()
    var alpha = 1.0
    /// `a, b, c, alpha` rather than `a b c / alpha`
    var isLegacy = false

    enum Channel {
        case number(Double)
        case percentage(Double)
        case angle(Double)
        /// `none`, which draws as zero
        case none

        var isPercentage: Bool {
            if case .percentage = self { true } else { false }
        }

        /// The value of a channel where 1% is `percent`
        func value(percent: Double) throws -> Double {
            switch self {
            case .number(let value): value
            case .percentage(let value): value * percent
            case .none: 0
            case .angle: throw XMLParser.Error.invalid
            }
        }
    }

    init(_ text: some StringProtocol) throws {
        guard var reader = XMLParser.CSSTokenReader(text) else { throw XMLParser.Error.invalid }
        reader.skipSpace()
        while !reader.isAtEnd {
            let comma = !channels.isEmpty && reader.take(.symbol(","))
            if channels.count == 1 {
                isLegacy = comma
            } else if channels.count == 3 {
                guard comma == isLegacy, comma || reader.take(.symbol("/")) else { throw XMLParser.Error.invalid }
                reader.skipSpace()
                alpha = min(max(try Self.channel(&reader).value(percent: 0.01), 0), 1)
                guard reader.isAtEnd else { throw XMLParser.Error.invalid }
                break
            } else if comma != (isLegacy && !channels.isEmpty) {
                throw XMLParser.Error.invalid
            }
            reader.skipSpace()
            channels.append(try Self.channel(&reader))
        }
        guard channels.count == 3 else { throw XMLParser.Error.invalid }
    }

    private static func channel(_ reader: inout XMLParser.CSSTokenReader) throws -> Channel {
        let channel: Channel
        switch reader.take() {
        case .number(let value, let unit)? where value.isFinite:
            switch unit {
            case "": channel = .number(value)
            case "%": channel = .percentage(value)
            case "deg": channel = .angle(value)
            case "grad": channel = .angle(value * 0.9)
            case "rad": channel = .angle(value * 180 / .pi)
            case "turn": channel = .angle(value * 360)
            default: throw XMLParser.Error.invalid
            }
        case .name("none")?:
            channel = .none
        default:
            throw XMLParser.Error.invalid
        }
        reader.skipSpace()
        return channel
    }

    func values(in space: ColorSpace) throws -> [Double] {
        let percents = space.percents
        return try channels.enumerated().map { index, channel in
            if index == space.hueIndex {
                switch channel {
                case .number(let value), .angle(let value): return value
                case .none: return 0
                case .percentage: throw XMLParser.Error.invalid
                }
            }
            return try channel.value(percent: percents[index])
        }
    }
}

// MARK: - Colour spaces

private enum HueInterpolation: String {
    case shorter, longer, increasing, decreasing

    /// The end of the turn from `start` (CSS Color 4 §12.4)
    func end(_ end: Double, from start: Double) -> Double {
        let turn = (end - start).truncatingRemainder(dividingBy: 360)
        let increasing = turn < 0 ? turn + 360 : turn
        switch self {
        case .increasing: return start + increasing
        case .decreasing: return start + (increasing > 0 ? increasing - 360 : 0)
        case .shorter: return start + (increasing > 180 ? increasing - 360 : increasing)
        case .longer:
            return start + (increasing > 0 && increasing < 180 ? increasing - 360 : increasing)
        }
    }
}

private enum ColorSpace: String {
    case srgb, hsl, hwb, lab, lch, oklab, oklch, xyz
    case srgbLinear = "srgb-linear"
    case displayP3 = "display-p3"
    case xyzD50 = "xyz-d50"
    case xyzD65 = "xyz-d65"

    typealias Vector = SIMD3<Double>

    var isPredefined: Bool {
        switch self {
        case .srgb, .srgbLinear, .displayP3, .xyz, .xyzD50, .xyzD65: true
        case .hsl, .hwb, .lab, .lch, .oklab, .oklch: false
        }
    }

    var hueIndex: Int? {
        switch self {
        case .hsl, .hwb: 0
        case .lch, .oklch: 2
        default: nil
        }
    }

    /// What 1% of each channel is
    var percents: [Double] {
        switch self {
        case .lab: [1, 1.25, 1.25]
        case .lch: [1, 1.5, 0]
        case .oklab: [0.01, 0.004, 0.004]
        case .oklch: [0.01, 0.004, 0]
        // saturation, lightness, whiteness and blackness are out of 100
        case .hsl, .hwb: [0, 1, 1]
        default: [0.01, 0.01, 0.01]
        }
    }

    func color(_ values: [Double], alpha: Double) -> DOM.Color {
        let vector = Vector(values[0], values[1], values[2])
        if let encoded = encodedSRGB(vector) {
            return Self.color(encoded: encoded, alpha: alpha) ?? Self.color(linear: Self.decode(encoded), alpha: alpha)
        }
        return Self.color(linear: linearSRGB(vector), alpha: alpha)
    }

    func mix(
        _ first: DOM.Color,
        _ second: DOM.Color,
        share: Double,
        alpha: Double,
        hue: HueInterpolation
    ) throws -> DOM.Color {
        let a = try Self.linear(first)
        let b = try Self.linear(second)
        var start = values(linear: a.color)
        var end = values(linear: b.color)
        let mixedAlpha = a.alpha + (b.alpha - a.alpha) * share
        guard mixedAlpha > 0 else { return .none }
        if let index = hueIndex {
            // the hue of a grey, or of a transparent colour, is the other colour's (§12.2)
            if isHueless(start) || a.alpha == 0 { start[index] = end[index] }
            if isHueless(end) || b.alpha == 0 { end[index] = start[index] }
            end[index] = hue.end(end[index], from: start[index])
        }
        // everything but the hue is weighted by alpha
        var mixed = (start * a.alpha * (1 - share) + end * b.alpha * share) / mixedAlpha
        if let index = hueIndex { mixed[index] = start[index] + (end[index] - start[index]) * share }
        return color([mixed.x, mixed.y, mixed.z], alpha: mixedAlpha * alpha)
    }
}

private extension ColorSpace {

    /// Linear light with sRGB primaries. Colours outside sRGB have channels outside 0...1.
    static func linear(_ color: DOM.Color) throws -> (color: Vector, alpha: Double) {
        switch color {
        case .none: return (.zero, 0)
        case .currentColor: throw XMLParser.Error.invalid
        case .keyword(let keyword):
            let (r, g, b) = keyword.rgbi
            return (decode(Vector(Double(r), Double(g), Double(b)) / 255), 1)
        case .hex(let r, let g, let b): return (decode(Vector(Double(r), Double(g), Double(b)) / 255), 1)
        case .rgbi(let r, let g, let b, let a):
            return (decode(Vector(Double(r), Double(g), Double(b)) / 255), Double(a))
        case .rgbf(let r, let g, let b, let a): return (decode(Vector(Double(r), Double(g), Double(b))), Double(a))
        case .p3(let r, let g, let b, let a):
            return (multiply(p3ToSRGB, decode(Vector(Double(r), Double(g), Double(b)))), Double(a))
        }
    }

    /// Display P3 keeps what sRGB cannot show. Anything outside it as well is clipped.
    static func color(linear: Vector, alpha: Double) -> DOM.Color {
        if let color = color(encoded: encode(linear), alpha: alpha) { return color }
        let wide = encode(multiply(srgbToP3, linear)).clamped(lowerBound: .zero, upperBound: .one)
        return .p3(DOM.Float(wide.x), DOM.Float(wide.y), DOM.Float(wide.z), DOM.Float(alpha))
    }

    static func color(encoded: Vector, alpha: Double) -> DOM.Color? {
        let clamped = encoded.clamped(lowerBound: .zero, upperBound: .one)
        let excess = clamped - encoded
        guard max(abs(excess.x), abs(excess.y), abs(excess.z)) < 1.0 / 512 else { return nil }
        return .rgbf(DOM.Float(clamped.x), DOM.Float(clamped.y), DOM.Float(clamped.z), DOM.Float(alpha))
    }

    /// The sRGB transfer function, continued through zero for colours outside the gamut
    static func encode(_ linear: Vector) -> Vector {
        func channel(_ value: Double) -> Double {
            let size = abs(value)
            let encoded = size <= 0.0031308 ? size * 12.92 : 1.055 * pow(size, 1 / 2.4) - 0.055
            return value < 0 ? -encoded : encoded
        }
        return Vector(channel(linear.x), channel(linear.y), channel(linear.z))
    }

    static func decode(_ encoded: Vector) -> Vector {
        func channel(_ value: Double) -> Double {
            let size = abs(value)
            let linear = size <= 0.04045 ? size / 12.92 : pow((size + 0.055) / 1.055, 2.4)
            return value < 0 ? -linear : linear
        }
        return Vector(channel(encoded.x), channel(encoded.y), channel(encoded.z))
    }

    /// Spaces defined on gamma-encoded sRGB need no conversion.
    func encodedSRGB(_ values: Vector) -> Vector? {
        switch self {
        case .srgb: return values
        case .hsl:
            return Self.rgb(
                hue: values.x,
                saturation: min(max(values.y / 100, 0), 1),
                lightness: min(max(values.z / 100, 0), 1)
            )
        case .hwb:
            let white = max(values.y / 100, 0)
            let black = max(values.z / 100, 0)
            if white + black >= 1 { return Vector(repeating: white / (white + black)) }
            let pure = Self.rgb(hue: values.x, saturation: 1, lightness: 0.5)
            return pure * (1 - white - black) + Vector(repeating: white)
        default: return nil
        }
    }

    static func rgb(hue: Double, saturation: Double, lightness: Double) -> Vector {
        func channel(_ offset: Double) -> Double {
            let k = (offset + hue / 30).truncatingRemainder(dividingBy: 12)
            let position = k < 0 ? k + 12 : k
            return lightness - saturation * min(lightness, 1 - lightness)
                * max(-1, min(position - 3, 9 - position, 1))
        }
        return Vector(channel(0), channel(8), channel(4))
    }

    func linearSRGB(_ values: Vector) -> Vector {
        switch self {
        case .srgb, .hsl, .hwb: return Self.decode(encodedSRGB(values) ?? values)
        case .srgbLinear: return values
        case .displayP3: return Self.multiply(Self.p3ToSRGB, Self.decode(values))
        case .xyz, .xyzD65: return Self.multiply(Self.xyzToSRGB, values)
        case .xyzD50: return Self.multiply(Self.xyzD50ToSRGB, values)
        case .lab:
            let y = (min(max(values.x, 0), 100) + 16) / 116
            let f = Vector(y + values.y / 500, y, y - values.z / 200)
            func inverse(_ t: Double) -> Double { t > 6.0 / 29 ? t * t * t : (116 * t - 16) * 27 / 24389 }
            return Self.multiply(
                Self.xyzD50ToSRGB,
                Vector(inverse(f.x), inverse(f.y), inverse(f.z)) * Self.whiteD50
            )
        case .oklab:
            let lab = Vector(min(max(values.x, 0), 1), values.y, values.z)
            let root = Self.multiply(Self.oklabToLMS, lab)
            return Self.multiply(Self.lmsToSRGB, root * root * root)
        case .lch: return ColorSpace.lab.linearSRGB(Self.cartesian(values))
        case .oklch: return ColorSpace.oklab.linearSRGB(Self.cartesian(values))
        }
    }

    func values(linear: Vector) -> Vector {
        switch self {
        case .srgb: return Self.encode(linear)
        case .srgbLinear: return linear
        case .displayP3: return Self.encode(Self.multiply(Self.srgbToP3, linear))
        case .xyz, .xyzD65: return Self.multiply(Self.srgbToXYZ, linear)
        case .xyzD50: return Self.multiply(Self.srgbToXYZD50, linear)
        case .hsl, .hwb:
            let rgb = Self.encode(linear).clamped(lowerBound: .zero, upperBound: .one)
            let high = rgb.max()
            let low = rgb.min()
            let chroma = high - low
            var hue = 0.0
            if chroma > 0 {
                if high == rgb.x {
                    hue = (rgb.y - rgb.z) / chroma
                } else if high == rgb.y {
                    hue = (rgb.z - rgb.x) / chroma + 2
                } else {
                    hue = (rgb.x - rgb.y) / chroma + 4
                }
                hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
            }
            if self == .hwb { return Vector(hue, low * 100, (1 - high) * 100) }
            let lightness = (high + low) / 2
            let range = min(lightness, 1 - lightness)
            return Vector(hue, range > 0 ? (high - lightness) / range * 100 : 0, lightness * 100)
        case .lab:
            let xyz = Self.multiply(Self.srgbToXYZD50, linear) / Self.whiteD50
            func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
            return Vector(116 * f(xyz.y) - 16, 500 * (f(xyz.x) - f(xyz.y)), 200 * (f(xyz.y) - f(xyz.z)))
        case .oklab:
            let lms = Self.multiply(Self.srgbToLMS, linear)
            return Self.multiply(Self.lmsToOklab, Vector(cbrt(lms.x), cbrt(lms.y), cbrt(lms.z)))
        case .lch: return Self.polar(ColorSpace.lab.values(linear: linear))
        case .oklch: return Self.polar(ColorSpace.oklab.values(linear: linear))
        }
    }

    func isHueless(_ values: Vector) -> Bool {
        switch self {
        case .hsl: values.y < 0.01
        case .hwb: values.y + values.z > 99.99
        case .lch: values.y < 0.02
        case .oklch: values.y < 0.0001
        default: false
        }
    }

    static func cartesian(_ lch: Vector) -> Vector {
        let angle = lch.z * .pi / 180
        return Vector(lch.x, max(lch.y, 0) * cos(angle), max(lch.y, 0) * sin(angle))
    }

    static func polar(_ lab: Vector) -> Vector {
        let hue = atan2(lab.z, lab.y) * 180 / .pi
        return Vector(lab.x, (lab.y * lab.y + lab.z * lab.z).squareRoot(), hue < 0 ? hue + 360 : hue)
    }

    static func multiply(_ rows: (Vector, Vector, Vector), _ vector: Vector) -> Vector {
        Vector((rows.0 * vector).sum(), (rows.1 * vector).sum(), (rows.2 * vector).sum())
    }

    // From the primaries and white points of CSS Color 4 §10, adapted with the Bradford method
    static let whiteD50 = Vector(0.3457 / 0.3585, 1, 0.2958 / 0.3585)
    static let srgbToXYZ = (
        Vector(0.412390799266, 0.357584339384, 0.180480788402),
        Vector(0.212639005872, 0.715168678768, 0.072192315361),
        Vector(0.019330818716, 0.119194779795, 0.950532152250)
    )
    static let xyzToSRGB = (
        Vector(3.240969941905, -1.537383177570, -0.498610760293),
        Vector(-0.969243636281, 1.875967501508, 0.041555057407),
        Vector(0.055630079697, -0.203976958889, 1.056971514243)
    )
    static let srgbToXYZD50 = (
        Vector(0.436065746874, 0.385151509590, 0.143078419965),
        Vector(0.222493177111, 0.716887013094, 0.060619809795),
        Vector(0.013923921463, 0.097081324231, 0.714099356816)
    )
    static let xyzD50ToSRGB = (
        Vector(3.134135852900, -1.617385998018, -0.490662217911),
        Vector(-0.978795476556, 1.916254377396, 0.033442873390),
        Vector(0.071955392558, -0.228976759815, 1.405386035113)
    )
    static let p3ToSRGB = (
        Vector(1.224940176281, -0.224940176281, 0),
        Vector(-0.042056954710, 1.042056954710, 0),
        Vector(-0.019637554590, -0.078636045551, 1.098273600141)
    )
    static let srgbToP3 = (
        Vector(0.822461968714, 0.177538031286, 0),
        Vector(0.033194198851, 0.966805801149, 0),
        Vector(0.017082630721, 0.072397440664, 0.910519928615)
    )
    // Oklab, by Björn Ottosson, between linear sRGB and the cone responses
    static let srgbToLMS = (
        Vector(0.4122214708, 0.5363325363, 0.0514459929),
        Vector(0.2119034982, 0.6806995451, 0.1073969566),
        Vector(0.0883024619, 0.2817188376, 0.6299787005)
    )
    static let lmsToSRGB = (
        Vector(4.076741661348, -3.307711590408, 0.230969928729),
        Vector(-1.268438004092, 2.609757400663, -0.341319396310),
        Vector(-0.004196086542, -0.703418614459, 1.707614700931)
    )
    static let lmsToOklab = (
        Vector(0.2104542553, 0.7936177850, -0.0040720468),
        Vector(1.9779984951, -2.4285922050, 0.4505937099),
        Vector(0.0259040371, 0.7827717662, -0.8086757660)
    )
    static let oklabToLMS = (
        Vector(0.999999998451, 0.396337792174, 0.215803758061),
        Vector(1.000000008882, -0.105561342324, -0.063854174772),
        Vector(1.000000054672, -0.089484182095, -1.291485537864)
    )
}
