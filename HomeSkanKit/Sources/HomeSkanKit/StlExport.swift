import Foundation

// Export of a room as STL files: walls (openings cut out), floor, ceiling, doors, windows and one file per piece of
// furniture. Port of HomeSku's `room/stl.ts`, to the byte.
//
// Conventions of the example files (BancMetal1.stl, Hdebout.stl…): text STL, millimetres, Y up, one single scale,
// closed meshes with outward normals. The frame is the plan's: the room is turned so its long side runs along X, the
// floor is at Y = 0 and the room is centred on the origin in X and Z. All files share this frame: imported together,
// they overlay. `manifest.csv` gives the bounding box of every file, to recentre a piece on its own origin.
//
// The plan's (x, y) becomes (X, Z) without mirroring: (X, Y up, Z) stays right-handed, like ARKit's frame.

/// The kind of a solid, which decides the file it goes to.
public enum SolidGroup: String, Equatable, Sendable {
    case walls, floor, ceiling, doors, windows, furniture
}

/// A closed volume: a wall piece, a slab, a piece of furniture… Coordinates are millimetres, in the exported frame
/// (metres, floor at Y = 0 while it still is a plan solid).
public struct StlSolid: Equatable, Sendable {
    public var group: SolidGroup
    public var name: String
    /// RoomPlan category, for a piece of furniture.
    public var category: String?
    public var triangles: [Triangle]

    public init(group: SolidGroup, name: String, category: String? = nil, triangles: [Triangle]) {
        self.group = group
        self.name = name
        self.category = category
        self.triangles = triangles
    }
}

public struct StlOptions: Sendable {
    /// Thickness of the walls (m), added towards the outside: the room keeps its measured size.
    public var wallThickness: Double
    /// Thickness of the floor (below Y = 0) and of the ceiling (above the ceiling height), in m.
    public var slabThickness: Double
    /// Thickness of window panes and door leaves (m).
    public var paneThickness: Double
    /// More volumes of the room, already in the plan frame (metres, floor at Y = 0), e.g. objects placed in it.
    public var extra: [StlSolid]

    public init(wallThickness: Double = 0.1, slabThickness: Double = 0.1, paneThickness: Double = 0.04, extra: [StlSolid] = []) {
        self.wallThickness = wallThickness
        self.slabThickness = slabThickness
        self.paneThickness = paneThickness
        self.extra = extra
    }
}

/// A file of an export.
public struct ExportFile: Equatable, Sendable {
    public let path: String
    public let data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }
}

/// An outer corner farther than this (in wall thicknesses) from the inner corner, so a very sharp angle, falls back to a plain offset.
private let maxMiter = 4.0

// MARK: - Triangulation and prisms

/// Inside the triangle `a, b, c` (counter-clockwise), edges included: a vertex lying on the diagonal of an ear
/// refuses it, otherwise the two neighbouring faces would not share their edge and the mesh would not be closed.
private func inside(_ p: Pt, _ a: Pt, _ b: Pt, _ c: Pt) -> Bool {
    let eps = 1e-9
    return StlPlane.cross(StlPlane.sub(b, a), StlPlane.sub(p, a)) >= -eps
        && StlPlane.cross(StlPlane.sub(c, b), StlPlane.sub(p, b)) >= -eps
        && StlPlane.cross(StlPlane.sub(a, c), StlPlane.sub(p, c)) >= -eps
}

/// The point is one of the three vertices (a polygon that touches itself at a point).
private func coincides(_ p: Pt, _ a: Pt, _ b: Pt, _ c: Pt) -> Bool {
    [a, b, c].contains { StlPlane.dist(p, $0) < 1e-9 }
}

/// Ear clipping of a simple polygon, counter-clockwise (positive signed area).
private func triangulate(_ ring: [Pt]) -> [(Pt, Pt, Pt)] {
    var left = Array(ring.indices)
    var out: [(Pt, Pt, Pt)] = []
    while left.count > 3 {
        var clipped = false
        var k = 0
        while k < left.count && !clipped {
            let i0 = left[(k + left.count - 1) % left.count]
            let i1 = left[k]
            let i2 = left[(k + 1) % left.count]
            let a = ring[i0], b = ring[i1], c = ring[i2]
            let turn = StlPlane.cross(StlPlane.sub(b, a), StlPlane.sub(c, b))
            if abs(turn) <= 1e-12 {
                // Three aligned points: the middle vertex is useless.
                left.remove(at: k)
                clipped = true
            } else if turn > 0
                && !left.contains(where: { j in
                    j != i0 && j != i1 && j != i2 && !coincides(ring[j], a, b, c) && inside(ring[j], a, b, c)
                })
            {
                out.append((a, b, c))
                left.remove(at: k)
                clipped = true
            }
            k += 1
        }
        // Degenerate polygon (self-intersection): close with a fan rather than loop forever.
        if !clipped {
            var j = 1
            while j + 1 < left.count {
                out.append((ring[left[0]], ring[left[j]], ring[left[j + 1]]))
                j += 1
            }
            return out
        }
    }
    if left.count == 3 { out.append((ring[left[0]], ring[left[1]], ring[left[2]])) }
    return out
}

/// Right prism over a plan polygon, from `y0` to `y1` (m). One tool for everything: slab, wall piece (trapezoid),
/// furniture (rectangle), pane. Each triangle is turned outwards according to the expected normal of its face.
public func prism(_ polygon: [Pt], _ y0: Double, _ y1: Double) -> [Triangle] {
    if polygon.count < 3 || y1 - y0 < 1e-6 { return [] }
    let ring = StlPlane.signedArea(polygon) < 0 ? Array(polygon.reversed()) : polygon
    var triangles: [Triangle] = []
    func at(_ p: Pt, _ y: Double) -> Vec3 { Vec3(p.x, y, p.y) }
    func emit(_ a: Vec3, _ b: Vec3, _ c: Vec3, _ outward: Vec3) {
        let n = StlPlane.cross3(StlPlane.sub3(b, a), StlPlane.sub3(c, a))
        if StlPlane.jsHypot(n.x, n.y, n.z) < 1e-12 { return }
        triangles.append(StlPlane.dot3(n, outward) < 0 ? Triangle(a, c, b) : Triangle(a, b, c))
    }

    for (a, b, c) in triangulate(ring) {
        emit(at(a, y0), at(b, y0), at(c, y0), Vec3(0, -1, 0))
        emit(at(a, y1), at(b, y1), at(c, y1), Vec3(0, 1, 0))
    }
    for (i, p) in ring.enumerated() {
        let q = ring[(i + 1) % ring.count]
        // Outwards of a polygon with positive area: right of p→q, that is (dz, -dx).
        let outward = Vec3(q.y - p.y, 0, -(q.x - p.x))
        emit(at(p, y0), at(q, y0), at(q, y1), outward)
        emit(at(p, y0), at(q, y1), at(p, y1), outward)
    }
    return triangles
}

// MARK: - Solids of a room

/// Normal of the wall towards the outside: the opposite of `inwardNormal` (walls run clockwise, y down).
private func outwardOf(_ d: Pt) -> Pt { Pt(x: d.y, y: -d.x) }

/// Outer corner between two consecutive walls: the intersection of their lines shifted by `t` outwards.
private func outerCorner(_ p: WallPanel, _ q: WallPanel, _ t: Double) -> Pt? {
    let dp = StlPlane.unit(StlPlane.sub(p.b, p.a))
    let dq = StlPlane.unit(StlPlane.sub(q.b, q.a))
    guard let hit = StlPlane.lineIntersection(
        StlPlane.add(p.a, StlPlane.scale(outwardOf(dp), t)), dp,
        StlPlane.add(q.a, StlPlane.scale(outwardOf(dq), t)), dq)
    else { return nil }
    return StlPlane.dist(hit, q.a) <= maxMiter * t ? hit : nil
}

private func wallSolids(_ analysis: RoomAnalysis, _ t: Double, _ pane: Double) -> [StlSolid] {
    let panels = wallPanels(analysis)
    var solids: [StlSolid] = []
    let ring = analysis.closed && panels.count >= 3

    for (i, panel) in panels.enumerated() {
        let d = StlPlane.unit(StlPlane.sub(panel.b, panel.a))
        let n = outwardOf(d)
        var outerA = StlPlane.add(panel.a, StlPlane.scale(n, t))
        var outerB = StlPlane.add(panel.b, StlPlane.scale(n, t))
        if ring {
            outerA = outerCorner(panels[(i + panels.count - 1) % panels.count], panel, t) ?? outerA
            outerB = outerCorner(panel, panels[(i + 1) % panels.count], t) ?? outerB
        }

        func inner(_ u: Double) -> Pt { StlPlane.add(panel.a, StlPlane.scale(d, u)) }
        func outer(_ u: Double) -> Pt {
            StlPlane.add(outerA, StlPlane.scale(StlPlane.sub(outerB, outerA), u / panel.length))
        }
        for (k, q) in panel.quads.enumerated() {
            let triangles = prism([inner(q.u0), inner(q.u1), outer(q.u1), outer(q.u0)], q.v0, q.v1)
            if !triangles.isEmpty {
                solids.append(StlSolid(group: .walls, name: "wall-\(panel.letter)-\(k + 1)", triangles: triangles))
            }
        }

        // Panes and leaves: a thin plate in the middle of the wall's thickness. An opening without a leaf has no volume.
        var counts: [OpeningKind: Int] = [.door: 0, .window: 0, .opening: 0]
        for hole in panel.holes {
            counts[hole.kind, default: 0] += 1
            if hole.kind == .opening { continue }
            let shift = (t - pane) / 2
            func at(_ u: Double, _ offset: Double) -> Pt {
                StlPlane.add(StlPlane.add(panel.a, StlPlane.scale(d, u)), StlPlane.scale(n, offset))
            }
            let triangles = prism(
                [at(hole.u0, shift), at(hole.u1, shift), at(hole.u1, shift + pane), at(hole.u0, shift + pane)],
                hole.v0, hole.v1)
            if !triangles.isEmpty {
                solids.append(StlSolid(
                    group: hole.kind == .door ? .doors : .windows,
                    name: "\(hole.kind.rawValue)-\(panel.letter)-\(counts[hole.kind] ?? 0)",
                    triangles: triangles))
            }
        }
    }
    return solids
}

/// `washerDryer` → `washer-dryer`: a safe file name. Mirrors the JavaScript chain (camel-case split, lower case,
/// everything but a–z and 0–9 becomes a dash, dashes trimmed).
private func slug(_ text: String, fallback: String = "item") -> String {
    var split = String.UnicodeScalarView()
    var previousIsLower = false
    for s in text.unicodeScalars {
        if previousIsLower, s.value >= 65, s.value <= 90 { split.append("-") }
        split.append(s)
        previousIsLower = s.value >= 97 && s.value <= 122
    }
    var out = ""
    var pendingDash = false
    for s in String(split).lowercased().unicodeScalars {
        let isWord = (s.value >= 97 && s.value <= 122) || (s.value >= 48 && s.value <= 57)
        if isWord {
            if pendingDash && !out.isEmpty { out.append("-") }
            pendingDash = false
            out.unicodeScalars.append(s)
        } else {
            pendingDash = true
        }
    }
    return out.isEmpty ? fallback : out
}

/// Every volume of the room in the plan frame (metres, floor at Y = 0), not centred yet: to place them elsewhere
/// before the export (a whole scene, a group of rooms). Empty when the room has nothing usable.
public func planSolids(_ analysis: RoomAnalysis, options: StlOptions = StlOptions()) -> [StlSolid] {
    if analysis.empty { return [] }
    var solids = wallSolids(analysis, options.wallThickness, min(options.paneThickness, options.wallThickness))

    let floor = prism(analysis.outline, -options.slabThickness, 0)
    if !floor.isEmpty { solids.append(StlSolid(group: .floor, name: "floor", triangles: floor)) }
    if analysis.kind != .outdoor && analysis.ceilingHeight > 0.5 {
        let ceiling = prism(analysis.outline, analysis.ceilingHeight, analysis.ceilingHeight + options.slabThickness)
        if !ceiling.isEmpty { solids.append(StlSolid(group: .ceiling, name: "ceiling", triangles: ceiling)) }
    }

    var perCategory: [String: Int] = [:]
    for o in analysis.objects {
        let triangles = prism(o.corners, o.base, o.base + o.height)
        if triangles.isEmpty { continue }
        let n = (perCategory[o.category] ?? 0) + 1
        perCategory[o.category] = n
        solids.append(StlSolid(group: .furniture, name: "\(slug(o.category))-\(n)", category: o.category, triangles: triangles))
    }
    solids.append(contentsOf: options.extra)
    return solids
}

/// Every volume of the room in the exported frame (mm). Empty when the room has nothing usable.
public func buildSolids(_ analysis: RoomAnalysis, options: StlOptions = StlOptions()) -> [StlSolid] {
    toExportFrame(planSolids(analysis, options: options))
}

/// Plan metres → millimetres, centred on the origin in X and Z (the floor stays at Y = 0). The centre is the one of
/// all the given volumes: a single room, or a whole scene.
public func toExportFrame(_ solids: [StlSolid]) -> [StlSolid] {
    var minX = Double.infinity, maxX = -Double.infinity, minZ = Double.infinity, maxZ = -Double.infinity
    for s in solids {
        for t in s.triangles {
            for v in [t.a, t.b, t.c] {
                minX = min(minX, v.x)
                maxX = max(maxX, v.x)
                minZ = min(minZ, v.z)
                maxZ = max(maxZ, v.z)
            }
        }
    }
    let cx = (minX + maxX) / 2
    let cz = (minZ + maxZ) / 2
    func mm(_ v: Vec3) -> Vec3 { Vec3((v.x - cx) * 1000, v.y * 1000, (v.z - cz) * 1000) }
    return solids.map { s in
        var copy = s
        copy.triangles = s.triangles.map { Triangle(mm($0.a), mm($0.b), mm($0.c)) }
        return copy
    }
}

// MARK: - Text

/// Prints with the C library, into a reusable buffer.
private func cFormat(_ format: String, _ value: Double) -> String {
    var buffer = [CChar](repeating: 0, count: 128)
    _ = withVaList([value]) { vsnprintf(&buffer, buffer.count, format, $0) }
    return String(cString: buffer)
}

/// Whether the significand of `value` ends with enough zero bits to be an exact decimal tie (see `jsRound`).
private func mayBeTie(_ value: Double) -> Bool {
    value.significandBitPattern.trailingZeroBitCount >= 20 || value.significandBitPattern == 0
}

/// `value.toExponential(6)` in JavaScript, then the exponent of `printf`: at least two digits, sign always. Both round
/// the exact value of the double; they only differ on an exact tie (JavaScript takes the larger magnitude, `printf` the
/// even digit), which is handled by nudging the value one ulp up before printing.
private func exponential6(_ value: Double) -> String {
    let magnitude = abs(value)
    var probe = magnitude
    if mayBeTie(magnitude) {
        let wide = cFormat("%.40e", magnitude)
        // d.dddddddd…e±xx: digits after the 7th significant one are "5" then only zeros: an exact tie.
        let digits = Array(wide.split(separator: "e")[0].replacingOccurrences(of: ".", with: ""))
        if digits.count > 8, digits[7] == "5", digits[8...].allSatisfy({ $0 == "0" }) { probe = magnitude.nextUp }
    }
    let text = cFormat("%.6e", probe)
    return value < 0 ? "-" + text : text
}

/// `-9.362806e-01` the way MeshLab writes it: two-digit exponent, one place kept for the sign.
func formatE(_ value: Double) -> String {
    let v = value == 0 ? 0 : value  // -0 prints as 0 in JavaScript
    return (v < 0 ? "" : " ") + exponential6(v)
}

/// `value.toFixed(1)` in JavaScript: exact rounding, ties away from zero, `-0` written `0.0`.
func toFixed1(_ value: Double) -> String {
    if value == 0 { return "0.0" }
    let magnitude = abs(value)
    var probe = magnitude
    // An exact tie needs a value ending in .25 or .75.
    let quarters = magnitude * 4
    if quarters == quarters.rounded(), quarters.truncatingRemainder(dividingBy: 2) == 1 { probe = magnitude.nextUp }
    let text = cFormat("%.1f", probe)
    return value < 0 ? "-" + text : text
}

/// Text STL, laid out like the MeshLab example files.
public func toAsciiStl(_ name: String, _ triangles: [Triangle]) -> String {
    var out = String()
    out.reserveCapacity(triangles.count * 420 + 64)
    out += "solid \(name)\n"
    for t in triangles {
        let n = StlPlane.cross3(StlPlane.sub3(t.b, t.a), StlPlane.sub3(t.c, t.a))
        var length = StlPlane.jsHypot(n.x, n.y, n.z)
        if length == 0 || length.isNaN { length = 1 }
        out += "  facet normal \(formatE(n.x / length)) \(formatE(n.y / length)) \(formatE(n.z / length))\n"
        out += "    outer loop\n"
        for p in [t.a, t.b, t.c] {
            out += "      vertex  \(formatE(p.x)) \(formatE(p.y)) \(formatE(p.z))\n"
        }
        out += "    endloop\n  endfacet\n"
    }
    out += "endsolid \(name)\n"
    return out
}

// MARK: - Files

private let groupFiles: [(group: SolidGroup, path: String)] = [
    (.walls, "walls.stl"), (.floor, "floor.stl"), (.ceiling, "ceiling.stl"), (.doors, "doors.stl"), (.windows, "windows.stl"),
]

/// A file to write: its path, what it holds (`group`, `category`) and its triangles.
struct FileSpec {
    var path: String
    var group: String
    var category: String
    var triangles: [Triangle]
}

/// Bounding box of a list of triangles: (min, max).
func bounds(_ triangles: [Triangle]) -> (min: Vec3, max: Vec3) {
    var lo = Vec3(.infinity, .infinity, .infinity)
    var hi = Vec3(-.infinity, -.infinity, -.infinity)
    for t in triangles {
        for v in [t.a, t.b, t.c] {
            lo = Vec3(min(lo.x, v.x), min(lo.y, v.y), min(lo.z, v.z))
            hi = Vec3(max(hi.x, v.x), max(hi.y, v.y), max(hi.z, v.z))
        }
    }
    return (lo, hi)
}

/// The files of a set of solids: `room.stl` (everything, for a quick look), one file per material, and
/// `furniture/<category>-<n>.stl` per piece. `prefix` puts them in a folder.
func fileSpecs(_ solids: [StlSolid], prefix: String = "", everything: String = "room.stl") -> [FileSpec] {
    var specs = [FileSpec(path: prefix + everything, group: "all", category: "", triangles: solids.flatMap(\.triangles))]
    for (group, path) in groupFiles {
        let triangles = solids.filter { $0.group == group }.flatMap(\.triangles)
        if !triangles.isEmpty { specs.append(FileSpec(path: prefix + path, group: group.rawValue, category: "", triangles: triangles)) }
    }
    for s in solids where s.group == .furniture {
        specs.append(FileSpec(path: "\(prefix)furniture/\(s.name).stl", group: "furniture", category: s.category ?? "", triangles: s.triangles))
    }
    return specs
}

func encodeSpec(_ spec: FileSpec) -> ExportFile {
    var name = spec.path
    if let slash = name.lastIndex(of: "/") { name = String(name[name.index(after: slash)...]) }
    if name.hasSuffix(".stl") { name.removeLast(4) }
    return ExportFile(path: spec.path, data: Data(toAsciiStl(name, spec.triangles).utf8))
}

/// The numbers of the manifest: the bounding box in millimetres, to a tenth.
func boxColumns(_ triangles: [Triangle]) -> [String] {
    let b = bounds(triangles)
    return [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z].map(toFixed1)
}

let manifestBox = "min_x_mm,min_y_mm,min_z_mm,max_x_mm,max_y_mm,max_z_mm"

/// The files of an export: `room.stl` (everything, for a quick look), one file per material (walls, floor, ceiling,
/// doors, windows), `furniture/<category>-<n>.stl` per piece, and `manifest.csv` with the bounding box of each (mm).
/// Empty when the room has nothing usable.
public func roomStlFiles(_ analysis: RoomAnalysis, options: StlOptions = StlOptions()) -> [ExportFile] {
    let solids = buildSolids(analysis, options: options)
    if solids.isEmpty { return [] }

    let specs = fileSpecs(solids)
    var manifest = "file,group,category,\(manifestBox)"
    for s in specs { manifest += "\n" + ([s.path, s.group, s.category] + boxColumns(s.triangles)).joined(separator: ",") }
    return specs.map(encodeSpec) + [ExportFile(path: "manifest.csv", data: Data((manifest + "\n").utf8))]
}

/// A safe file name for an export: `Salon d'été` → `salon-d-ete`. Accents are dropped, anything else becomes a dash;
/// `room` when nothing is left.
public func exportName(_ roomName: String) -> String {
    var plain = String.UnicodeScalarView()
    for s in roomName.decomposedStringWithCanonicalMapping.unicodeScalars where !s.properties.isDiacritic {
        plain.append(s)
    }
    return slug(String(plain), fallback: "room")
}
