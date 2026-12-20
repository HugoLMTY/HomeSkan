import Foundation

// The few 2D/3D helpers the STL export needs. Same maths as HomeSku's `room/geometry.ts` and `room/stl.ts`, kept in a
// namespace of their own (`StlPlane`) so they cannot clash with the analyzer's helpers.

/// A point or vector of the exported 3D frame: X and Z on the floor, Y up.
public struct Vec3: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// A triangle, counter-clockwise seen from outside (the normal comes out of the solid).
public struct Triangle: Equatable, Sendable {
    public var a: Vec3
    public var b: Vec3
    public var c: Vec3

    public init(_ a: Vec3, _ b: Vec3, _ c: Vec3) {
        self.a = a
        self.b = b
        self.c = c
    }
}

enum StlPlane {
    static func add(_ a: Pt, _ b: Pt) -> Pt { Pt(x: a.x + b.x, y: a.y + b.y) }
    static func sub(_ a: Pt, _ b: Pt) -> Pt { Pt(x: a.x - b.x, y: a.y - b.y) }
    static func scale(_ a: Pt, _ k: Double) -> Pt { Pt(x: a.x * k, y: a.y * k) }
    static func dot(_ a: Pt, _ b: Pt) -> Double { a.x * b.x + a.y * b.y }
    static func cross(_ a: Pt, _ b: Pt) -> Double { a.x * b.y - a.y * b.x }
    static func dist(_ a: Pt, _ b: Pt) -> Double { jsHypot(a.x - b.x, a.y - b.y) }

    static func unit(_ v: Pt) -> Pt {
        let n = jsHypot(v.x, v.y)
        return n > 1e-9 ? Pt(x: v.x / n, y: v.y / n) : Pt(x: 1, y: 0)
    }

    /// Intersection of the lines `p + t·d` and `q + u·e`; nil when they are parallel.
    static func lineIntersection(_ p: Pt, _ d: Pt, _ q: Pt, _ e: Pt) -> Pt? {
        let den = cross(d, e)
        if abs(den) < 1e-9 { return nil }
        let t = cross(sub(q, p), e) / den
        return add(p, scale(d, t))
    }

    /// Shoelace formula: positive when the polygon turns clockwise on screen (Y down).
    static func signedArea(_ pts: [Pt]) -> Double {
        var sum = 0.0
        for i in 0..<pts.count { sum += cross(pts[i], pts[(i + 1) % pts.count]) }
        return sum / 2
    }

    /// `Math.hypot` as V8 computes it (scaled by the largest term, Kahan-summed). The system `hypot` can differ in the
    /// last bit, which would be enough to change a digit of the exported text now and then.
    static func jsHypot(_ values: Double...) -> Double {
        var maxValue = 0.0
        for v in values {
            if v.isInfinite { return .infinity }
            if v.isNaN { return .nan }
            maxValue = Swift.max(maxValue, abs(v))
        }
        if maxValue == 0 { return 0 }
        var sum = 0.0
        var compensation = 0.0
        for v in values {
            let n = abs(v) / maxValue
            let summand = n * n - compensation
            let preliminary = sum + summand
            compensation = (preliminary - sum) - summand
            sum = preliminary
        }
        return sum.squareRoot() * maxValue
    }

    static func sub3(_ a: Vec3, _ b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func dot3(_ a: Vec3, _ b: Vec3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    static func cross3(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
}
