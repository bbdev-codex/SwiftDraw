// SwiftDraw fork addition. Distributed under the zlib license in LICENSE.txt.

import Foundation
import SwiftDrawDOM

extension FilterBitmap {
    // Filter Effects 1 §§9.10 and 9.19. Work in the coordinate system of the
    // filtered element. In particular, a transform also transforms the light.
    func lit(
        by model: LayerTree.FilterLayer.Lighting,
        color: SIMD4<Float>,
        transform: LayerTree.Transform.Matrix,
        linear: Bool
    ) -> FilterBitmap {
        var result = FilterBitmap(width: width, height: height)
        guard width > 0, height > 0, let inverse = transform.invertedMatrix() else { return result }
        let shader = LightingShader(model, color: color, transform: transform, inverse: inverse, linear: linear)
        let kernel = model.kernelUnitLength.map { FilterKernelGrid(units: $0, transform: transform) }
        pixels.withUnsafeBufferPointer { input in
            result.pixels.withUnsafeMutableBufferPointer { output in
                guard let source = input.baseAddress, let destination = output.baseAddress else { return }
                let map = FilterHeightMap(alpha: source + 3, width: width, height: height)
                let bytes = UnsafeMutableRawPointer(destination)
                for y in 0..<height {
                    guard !Task.isCancelled else { return }
                    var x = 0
                    while x < width {
                        let offset = 4 * (y * width + x)
                        let slope: FilterHeightMap.Gradient
                        if let kernel {
                            slope = map.gradient(x: x, y: y, kernel: kernel)
                        } else {
                            slope = map.gradient(x: x, y: y)
                        }
                        let value = shader.shade(x: x, y: y, alpha: source[offset + 3], slope: slope)
                        Self.store(value, bytes, offset)
                        x += 1
                    }
                }
            }
        }
        return result
    }
}

private struct LightingShader {
    // Double precision keeps normalization finite even after multiplying large
    // valid SVG coordinates, transforms and surface heights.
    struct Vector {
        let x: Double
        let y: Double
        let z: Double

        init(_ x: Double, _ y: Double, _ z: Double) {
            self.x = x
            self.y = y
            self.z = z
        }

        init(_ value: SIMD3<Float>) {
            self.init(Double(value.x), Double(value.y), Double(value.z))
        }

        func dot(_ v: Vector) -> Double {
            x * v.x + y * v.y + z * v.z
        }

        var unit: Vector {
            let length = dot(self).squareRoot()
            guard length > 0, length.isFinite else { return Vector(0, 0, 0) }
            return Vector(x / length, y / length, z / length)
        }

        var halfwayToEye: Vector { Vector(x, y, z + 1).unit }
    }

    enum Light {
        case distant(Vector)
        case point(Vector)
        case spot(Vector, axis: Vector, threshold: Double, exponent: Double)
    }

    let light: Light
    let inverse: LayerTree.Transform.Matrix
    let nx: Double
    let ny: Double
    let mx: Double
    let my: Double
    let height: Double
    let color: Vector
    let exponent: Double?
    let linear: Bool
    let encoding: UnsafePointer<Float>

    init(
        _ model: LayerTree.FilterLayer.Lighting,
        color: SIMD4<Float>,
        transform: LayerTree.Transform.Matrix,
        inverse: LayerTree.Transform.Matrix,
        linear: Bool
    ) {
        self.inverse = inverse
        self.linear = linear
        self.encoding = FilterBitmap.encodingTable
        self.exponent = model.specularExponent.map(Double.init)
        let height = Double(model.surfaceScale)
        self.height = height / 255
        if let unit = model.kernelUnitLength {
            self.nx = -height / Double(unit.x)
            self.ny = 0
            self.mx = 0
            self.my = -height / Double(unit.y)
        } else {
            // The device-space gradient is a covector, transformed by the transpose.
            self.nx = -height * Double(transform.a)
            self.ny = -height * Double(transform.b)
            self.mx = -height * Double(transform.c)
            self.my = -height * Double(transform.d)
        }
        func component(_ value: Float) -> Double {
            let byte = Int(FilterBitmap.clamp01(value) * 255 + 0.5)
            let channel = linear ? FilterBitmap.linearTable[byte] : value
            return Double(channel) * Double(model.constant)
        }
        self.color = Vector(component(color.x), component(color.y), component(color.z))
        func radians(_ degrees: Float) -> Double {
            Double(degrees).truncatingRemainder(dividingBy: 360) * .pi / 180
        }
        switch model.source {
        case .distant(let azimuth, let elevation):
            let a = radians(azimuth)
            let e = radians(elevation)
            let direction = Vector(cos(a) * cos(e), sin(a) * cos(e), sin(e))
            self.light = .distant(model.specularExponent == nil ? direction : direction.halfwayToEye)
        case .point(let position):
            self.light = .point(Vector(position))
        case .spot(let origin, let target, let exponent, let angle):
            let p = Vector(origin)
            let t = Vector(target)
            // The axis points towards the source, like the vector used for shading.
            let axis = Vector(p.x - t.x, p.y - t.y, p.z - t.z).unit
            let threshold = angle.map { max(0, cos(radians($0))) } ?? 0
            self.light = .spot(p, axis: axis, threshold: threshold, exponent: Double(exponent))
        }
    }

    func shade(x: Int, y: Int, alpha: UInt8, slope: FilterHeightMap.Gradient) -> UInt32 {
        let normal = Vector(nx * slope.x + ny * slope.y, mx * slope.x + my * slope.y, 1).unit
        let alignment: Double
        var strength = 1.0
        switch light {
        case .distant(let direction):
            alignment = normal.dot(direction)
        case .point(let position), .spot(let position, _, _, _):
            let px = Double(x) + 0.5
            let py = Double(y) + 0.5
            let u = Double(inverse.a) * px + Double(inverse.c) * py + Double(inverse.tx)
            let v = Double(inverse.b) * px + Double(inverse.d) * py + Double(inverse.ty)
            let direction = Vector(position.x - u, position.y - v, position.z - Double(alpha) * height).unit
            alignment = normal.dot(exponent == nil ? direction : direction.halfwayToEye)
            if case .spot(_, let axis, let threshold, let focus) = light {
                let cosine = direction.dot(axis)
                guard cosine > 0, cosine >= threshold else { return exponent == nil ? 0xff00_0000 : 0 }
                if focus < 0 {
                    // The beam can amplify a dim reflection. Combine both powers before
                    // exponentiating so they can cancel even when each would overflow
                    // or underflow. A finite gain keeps zero colour components zero.
                    let power = exponent ?? 1
                    guard alignment > 0 || power == 0 else { return pixel(strength: 0) }
                    let reflection = power == 0 ? 0 : power * log(min(1, alignment))
                    let gain = exp(focus * log(min(1, cosine)) + reflection)
                    return pixel(strength: min(gain, Double.greatestFiniteMagnitude))
                }
                strength = pow(min(1, cosine), focus)
            }
        }
        let cosine = min(1, max(0, alignment))
        strength *= exponent.map { pow(cosine, $0) } ?? cosine
        return pixel(strength: strength)
    }

    private func pixel(strength: Double) -> UInt32 {
        let r = Float(color.x * strength)
        let g = Float(color.y * strength)
        let b = Float(color.z * strength)
        // The specular components already contain the intensity. Their maximum
        // gives coverage, so premultiplying a second time would dim highlights.
        let a: Float = exponent == nil ? 1 : max(r, max(g, b))
        return FilterBitmap.quantize(FilterPixel(r: r, g: g, b: b, a: a), linear: linear, encoding: encoding)
    }
}
