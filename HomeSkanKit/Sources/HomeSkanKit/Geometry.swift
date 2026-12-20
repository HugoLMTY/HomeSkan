import Foundation

// Small plan geometry helpers, ported from HomeSku's `src/lib/room/geometry.ts`. The order of the floating-point
// operations follows the TypeScript on purpose, so both give the same numbers. Plan points use the `Pt` of
// AnalysisTypes (x to the right, y down on screen).

extension Pt {
    public static func + (a: Pt, b: Pt) -> Pt { Pt(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: Pt, b: Pt) -> Pt { Pt(x: a.x - b.x, y: a.y - b.y) }
    public static func * (a: Pt, k: Double) -> Pt { Pt(x: a.x * k, y: a.y * k) }
}

/// `Math.hypot(x, y)` as V8 computes it (scaled by the largest value, Kahan-summed squares). The C `hypot` can differ in
/// the last bit, and the analysis has decisions that sit exactly on a threshold (a 0.05 m wall gap against a 0.05 m slack).
func jsHypot(_ x: Double, _ y: Double) -> Double {
    let values = [abs(x), abs(y)]
    let largest = max(values[0], values[1])
    if largest.isNaN || values.contains(where: \.isNaN) { return values.contains(.infinity) ? .infinity : .nan }
    if largest == 0 || largest == .infinity { return largest }
    var sum = 0.0
    var compensation = 0.0
    for v in values {
        let n = v / largest
        let summand = n * n - compensation
        let preliminary = sum + summand
        compensation = (preliminary - sum) - summand
        sum = preliminary
    }
    return sum.squareRoot() * largest
}

func dot(_ a: Pt, _ b: Pt) -> Double { a.x * b.x + a.y * b.y }
func cross(_ a: Pt, _ b: Pt) -> Double { a.x * b.y - a.y * b.x }
func dist(_ a: Pt, _ b: Pt) -> Double { jsHypot(a.x - b.x, a.y - b.y) }
func mid(_ a: Pt, _ b: Pt) -> Pt { Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

/// The vector scaled to length 1; (1, 0) when it is too short to have a direction.
func unit(_ v: Pt) -> Pt {
    let n = jsHypot(v.x, v.y)
    return n > 1e-9 ? Pt(x: v.x / n, y: v.y / n) : Pt(x: 1, y: 0)
}

func rotate(_ p: Pt, _ angle: Double) -> Pt {
    let c = cos(angle)
    let s = sin(angle)
    return Pt(x: p.x * c - p.y * s, y: p.x * s + p.y * c)
}

func distToSegment(_ p: Pt, _ a: Pt, _ b: Pt) -> Double {
    let ab = b - a
    let l2 = dot(ab, ab)
    if l2 < 1e-12 { return dist(p, a) }
    let t = max(0, min(1, dot(p - a, ab) / l2))
    return dist(p, a + ab * t)
}

/// Intersection of the lines `p + t·d` and `q + u·e`; nil when they are parallel.
func lineIntersection(_ p: Pt, _ d: Pt, _ q: Pt, _ e: Pt) -> Pt? {
    let den = cross(d, e)
    if abs(den) < 1e-9 { return nil }
    let t = cross(q - p, e) / den
    return p + d * t
}

/// Signed area (shoelace): positive when the polygon turns clockwise on screen (y down).
func signedArea(_ pts: [Pt]) -> Double {
    var sum = 0.0
    for i in 0..<pts.count { sum += cross(pts[i], pts[(i + 1) % pts.count]) }
    return sum / 2
}

/// The outline pushed outwards by `d` (m), every side staying parallel to itself (a roof overhang). A very sharp
/// angle is cut at `2·d` from its vertex so it makes no spike; repeated points are ignored. An outline without area
/// comes back as it was.
func growPolygon(_ pts: [Pt], _ d: Double) -> [Pt] {
    let ring = pts.enumerated().filter { i, p in dist(p, pts[(i + pts.count - 1) % pts.count]) > 1e-6 }.map(\.element)
    let area = signedArea(ring)
    if ring.count < 3 || abs(area) < 1e-9 || d == 0 { return pts }
    // Positive area: the outline turns counter-clockwise (y up), so the outside is on the right of each side.
    let side: Double = area > 0 ? 1 : -1
    func normal(_ a: Pt, _ b: Pt) -> Pt {
        let e = unit(b - a)
        return Pt(x: side * e.y, y: -side * e.x)
    }
    return ring.enumerated().map { i, p in
        let n1 = normal(ring[(i + ring.count - 1) % ring.count], p)
        let n2 = normal(p, ring[(i + 1) % ring.count])
        let sum = n1 + n2
        // A U-turn (two sides going back over each other): push along the first one.
        if jsHypot(sum.x, sum.y) < 1e-6 { return p + n1 * d }
        let m = unit(sum)
        return p + m * min(d / dot(m, n1), 2 * d)
    }
}

func polygonPerimeter(_ pts: [Pt]) -> Double {
    var sum = 0.0
    for i in 0..<pts.count { sum += dist(pts[i], pts[(i + 1) % pts.count]) }
    return sum
}

/// Turning angle (0...π) at vertex `v` between the sides `p→v` and `v→q`.
func turnAngle(_ p: Pt, _ v: Pt, _ q: Pt) -> Double {
    let d1 = v - p
    let d2 = q - v
    return abs(atan2(cross(d1, d2), dot(d1, d2)))
}

/// Convex hull (Andrew's monotone chain), counter-clockwise in mathematical axes.
func convexHull(_ points: [Pt]) -> [Pt] {
    // Equal points are identical values, so the sort's stability does not matter here.
    let pts = points.sorted { a, b in
        let dx = a.x - b.x
        return (dx != 0 ? dx : a.y - b.y) < 0
    }
    if pts.count < 3 { return pts }

    func turn(_ o: Pt, _ a: Pt, _ b: Pt) -> Double { cross(a - o, b - o) }
    var lower: [Pt] = []
    for p in pts {
        while lower.count >= 2 && turn(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 { lower.removeLast() }
        lower.append(p)
    }
    var upper: [Pt] = []
    for p in pts.reversed() {
        while upper.count >= 2 && turn(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 { upper.removeLast() }
        upper.append(p)
    }
    return Array(lower.dropLast()) + Array(upper.dropLast())
}

func median(_ values: [Double]) -> Double {
    if values.isEmpty { return 0 }
    let sorted = values.sorted()
    let m = sorted.count / 2
    return sorted.count % 2 == 1 ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2
}

// MARK: Reading RoomPlan transforms (columns: local x, y, z, then translation)

/// Anything RoomPlan placed in the room: a size and a 4x4 transform.
protocol Placed {
    var dimensions: [Double] { get }
    var transform: [Double] { get }
}

extension Surface: Placed {}
extension RoomObject: Placed {}

struct Point3 {
    var x: Double
    var y: Double
    var z: Double
}

/// The element's centre in the world.
func centerOf(_ m: [Double]) -> Point3 { Point3(x: m[12], y: m[13], z: m[14]) }

/// The local x axis projected on the floor plan, normalised.
func planAxisX(_ m: [Double]) -> Pt { unit(Pt(x: m[0], y: m[2])) }

/// The local z axis (a wall's normal) projected on the floor plan, normalised.
func planAxisZ(_ m: [Double]) -> Pt { unit(Pt(x: m[8], y: m[10])) }

/// A wall, door or window seen from above: a segment as wide as the element.
struct Segment {
    var a: Pt
    var b: Pt
    var center: Pt
    var length: Double
}

func surfaceSegment(_ s: Placed) -> Segment {
    let c = centerOf(s.transform)
    let center = Pt(x: c.x, y: c.z)
    let half = planAxisX(s.transform) * (s.dimensions[0] / 2)
    return Segment(a: center - half, b: center + half, center: center, length: s.dimensions[0])
}

/// The footprint of an object: its width × depth rectangle, turned as its transform says.
func footprintCorners(_ s: Placed) -> [Pt] {
    let c = centerOf(s.transform)
    let center = Pt(x: c.x, y: c.z)
    let ux = planAxisX(s.transform) * (s.dimensions[0] / 2)
    let uz = planAxisZ(s.transform) * (s.dimensions[2] / 2)
    return [
        center + ux + uz,
        center - ux + uz,
        center - ux - uz,
        center + ux - uz,
    ]
}
