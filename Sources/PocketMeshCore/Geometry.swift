#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public typealias Vec2 = SIMD2<Double>
public typealias Vec3 = SIMD3<Double>
public typealias Vec4 = SIMD4<Double>

extension SIMD2 where Scalar == Double {
    func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    func cross(_ o: Vec2) -> Double { x * o.y - y * o.x }
    var length: Double { dot(self).squareRoot() }
}

extension SIMD3 where Scalar == Double {
    public func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }

    public func cross(_ o: Vec3) -> Vec3 {
        Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
    }

    public var length: Double { dot(self).squareRoot() }

    /// Unit length, or nil when there is no direction.
    public var direction: Vec3? {
        let l = length
        return l > 0 && l.isFinite ? self / l : nil
    }

    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }

    static func unit(_ axis: Int) -> Vec3 {
        var v = Vec3.zero
        v[axis] = 1
        return v
    }
}

/// Sine in degrees, exact at multiples of 90 so that right-angle turns stay exact.
func sinDegrees(_ degrees: Double) -> Double {
    let d = degrees.truncatingRemainder(dividingBy: 360)
    switch abs(d) {
    case 0, 180: return 0
    case 90: return d > 0 ? 1 : -1
    case 270: return d > 0 ? -1 : 1
    default: return sin(d * .pi / 180)
    }
}

/// Cosine in degrees, exact at multiples of 90.
func cosDegrees(_ degrees: Double) -> Double {
    let d = abs(degrees.truncatingRemainder(dividingBy: 360))
    switch d {
    case 0: return 1
    case 90, 270: return 0
    case 180: return -1
    default: return cos(d * .pi / 180)
    }
}

/// The power of ten at or below `x`.
func powerOfTen(below x: Double) -> Double { pow(10, floor(log10(x))) }

public struct Bounds: Equatable, Sendable {
    public var min: Vec3
    public var max: Vec3

    public init(min: Vec3, max: Vec3) {
        self.min = min
        self.max = max
    }

    /// Nil when there are no points.
    public init?(_ points: some Sequence<Vec3>) {
        var points = points.makeIterator()
        guard let first = points.next() else { return nil }
        self.init(min: first, max: first)
        while let p = points.next() {
            min = pointwiseMin(min, p)
            max = pointwiseMax(max, p)
        }
    }

    public var size: Vec3 { max - min }
    public var center: Vec3 { min + (max - min) / 2 }
    public var diagonal: Double { size.length }
}

/// Moves points from one space to another: p.x * x + p.y * y + p.z * z + origin.
public struct Transform: Equatable, Sendable {
    var x = Vec3(1, 0, 0)
    var y = Vec3(0, 1, 0)
    var z = Vec3(0, 0, 1)
    var origin = Vec3.zero

    init() {}

    /// translate * Rz * Ry * Rx * scale, with angles in degrees.
    init(translate: Vec3, rotate: Vec3, scale: Vec3) {
        let cx = cosDegrees(rotate.x), sx = sinDegrees(rotate.x)
        let cy = cosDegrees(rotate.y), sy = sinDegrees(rotate.y)
        let cz = cosDegrees(rotate.z), sz = sinDegrees(rotate.z)
        x = Vec3(cz * cy, sz * cy, -sy) * scale.x
        let yx: Double = cz * sy * sx - sz * cx
        let yy: Double = sz * sy * sx + cz * cx
        y = Vec3(yx, yy, cy * sx) * scale.y
        let zx: Double = cz * sy * cx + sz * sx
        let zy: Double = sz * sy * cx - cz * sx
        z = Vec3(zx, zy, cy * cx) * scale.z
        origin = translate
    }

    func point(_ p: Vec3) -> Vec3 { vector(p) + origin }

    func vector(_ v: Vec3) -> Vec3 {
        let a = x * v.x, b = y * v.y, c = z * v.z
        return a + b + c
    }

    /// Applies this transform first and `outer` second.
    func followed(by outer: Transform) -> Transform {
        var out = Transform()
        out.x = outer.vector(x)
        out.y = outer.vector(y)
        out.z = outer.vector(z)
        out.origin = outer.point(origin)
        return out
    }

    private var determinant: Double { x.dot(y.cross(z)) }

    /// Solves `vector(result) == v`. Nil when numbers overflow or vanish.
    func inverseVector(_ v: Vec3) -> Vec3? {
        let d = determinant
        guard d != 0, d.isFinite else { return nil }
        let out = Vec3(v.dot(y.cross(z)), v.dot(z.cross(x)), v.dot(x.cross(y))) / d
        return out.isFinite ? out : nil
    }

    /// The direction of a surface normal after the transform. It stays at a right angle to the surface
    /// under any scale.
    func normal(_ n: Vec3) -> Vec3 {
        let a = y.cross(z) * n.x, b = z.cross(x) * n.y, c = x.cross(y) * n.z
        let sum = determinant < 0 ? -(a + b + c) : a + b + c
        return sum.direction ?? n
    }
}
