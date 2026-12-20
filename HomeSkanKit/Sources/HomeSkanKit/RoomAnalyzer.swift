import Foundation

// Reading a room: outline, dimensions, shape, openings and furniture. A port of HomeSku's `src/lib/room/analyze.ts`;
// same constants and same algorithm, so the numbers match the TypeScript's.

/// Largest gap (m) between two wall ends for them to count as joined.
private let joinTolerance = 0.4
/// Largest distance (m) between a corner computed by intersection and the raw joint of the walls.
private let maxCornerShift = 0.75
/// Below this turn, two consecutive walls are aligned (one wall).
private let straightTurn = (12 * Double.pi) / 180
/// Tolerance around 90° to call an angle a right angle.
private let rightAngleTolerance = (15 * Double.pi) / 180
/// Largest distance (m) between an opening and the wall that holds it.
private let openingReach = 0.6
/// Largest distance (m) between an object and a wall to call it against the wall.
private let againstWall = 0.25
/// Largest distance (m) to the room's centre to call an object central.
private let centralRadius = 0.9
/// An object whose base is lower than this (m) above the floor stands on the floor.
private let floorStandingMaxBase = 0.3

/// Widest gap (m) without a wall between the two ends of the walls of a room open on one side.
private let maxBridge = 3.0
/// The walls the chain leaves aside must be scraps (m) for the outline to be the room's.
private let maxLeftOver = 0.3
/// Below this (m) the two ends are level and the wall-less edge joins them straight.
private let squareSlack = 0.05
/// Smallest area (m²) for a floor.
private let minBridgedArea = 0.5
/// A vertex of `joints` is kept even between two aligned walls, within this distance (m).
private let jointTolerance = 0.05
/// A wall shorter than this (m) gives no direction to the plan of an open room (a cut corner, a scrap).
private let minGuideWall = 0.3

private let emptyBounds = Bounds(minX: 0, minY: 0, maxX: 0, maxY: 0)

private func wallLetter(_ index: Int) -> String {
    if index < 26, let scalar = Unicode.Scalar(65 + index) { return String(Character(scalar)) }
    return "W\(index + 1)"
}

private struct Chained {
    var a: Pt
    var b: Pt
}

/// The index of the longest segment (the first one on a tie), as `reduce` does in the TypeScript.
private func longestIndex(_ segs: [Segment]) -> Int {
    var best = 0
    for (i, s) in segs.enumerated() where s.length > segs[best].length { best = i }
    return best
}

/// Chains the walls end to end from the longest; `closed` when the loop comes back to its start.
private func chainWalls(_ segs: [Segment]) -> (chain: [Chained], closed: Bool, extra: Int) {
    var remaining = Array(segs.indices)
    let start = longestIndex(segs)
    remaining.removeAll { $0 == start }
    var chain = [Chained(a: segs[start].a, b: segs[start].b)]

    while true {
        let end = chain[chain.count - 1].b
        var pick: (index: Int, flip: Bool, d: Double)?
        for i in remaining {
            let s = segs[i]
            for flip in [false, true] {
                let d = dist(flip ? s.b : s.a, end)
                if d <= joinTolerance && (pick == nil || d < pick!.d) { pick = (i, flip, d) }
            }
        }
        guard let found = pick else { break }
        remaining.removeAll { $0 == found.index }
        let s = segs[found.index]
        chain.append(found.flip ? Chained(a: s.b, b: s.a) : Chained(a: s.a, b: s.b))
    }

    let closed = chain.count >= 3 && dist(chain[chain.count - 1].b, chain[0].a) <= joinTolerance
    return (chain, closed, remaining.count)
}

/// The corner between two chained walls. RoomPlan walls sometimes stop a bit short, so they are extended to their
/// intersection (no further than `maxCornerShift`).
private func cornerOf(_ cur: Chained, _ next: Chained) -> Pt {
    let joint = mid(cur.b, next.a)
    let d1 = unit(cur.b - cur.a)
    let d2 = unit(next.b - next.a)
    if abs(cross(d1, d2)) > 0.2 {
        if let hit = lineIntersection(cur.a, d1, next.a, d2), dist(hit, joint) <= maxCornerShift { return hit }
    }
    return joint
}

/// Whether two segments really cross (a shared end does not count).
private func segmentsCross(_ p1: Pt, _ p2: Pt, _ p3: Pt, _ p4: Pt) -> Bool {
    let e = 1e-9
    let d1 = cross(p2 - p1, p3 - p1)
    let d2 = cross(p2 - p1, p4 - p1)
    let d3 = cross(p4 - p3, p1 - p3)
    let d4 = cross(p4 - p3, p2 - p3)
    return ((d1 > e && d2 < -e) || (d1 < -e && d2 > e)) && ((d3 > e && d4 < -e) || (d3 < -e && d4 > e))
}

/// An outline that does not cross itself.
private func isSimple(_ ring: [Pt]) -> Bool {
    let n = ring.count
    for i in 0..<n {
        var j = i + 2
        while j < n {
            defer { j += 1 }
            if i == 0 && j == n - 1 { continue }
            if segmentsCross(ring[i], ring[(i + 1) % n], ring[j], ring[(j + 1) % n]) { return false }
        }
    }
    return true
}

/// The floor of a room whose walls do not close on one side only (a corridor open on another room): the walls chained
/// in both directions from the longest, then the remaining opening closed by a wall-less edge. When the two walls on
/// either side are parallel (the end of a corridor) the edge is square: the shorter wall is extended to the level of
/// the other; when they meet (a missing corner) the edge goes through their intersection. nil (the convex hull stays)
/// when walls that are not scraps are left aside, when the opening is wider than `maxBridge`, or when the outline
/// crosses itself.
private func bridgedOutline(_ segs: [Segment]) -> [Pt]? {
    if segs.count < 3 { return nil }
    var remaining = Array(segs.indices)
    let start = longestIndex(segs)
    remaining.removeAll { $0 == start }
    var chain = [Chained(a: segs[start].a, b: segs[start].b)]

    /// The wall with an end touching `at`, turned to start from there (`from`) or to arrive there.
    func next(_ at: Pt, _ from: Bool) -> Chained? {
        var pick: (index: Int, flip: Bool, d: Double)?
        for i in remaining {
            let s = segs[i]
            for flip in [false, true] {
                let end = from == flip ? s.b : s.a
                let d = dist(end, at)
                if d <= joinTolerance && (pick == nil || d < pick!.d) { pick = (i, flip, d) }
            }
        }
        guard let found = pick else { return nil }
        remaining.removeAll { $0 == found.index }
        let s = segs[found.index]
        return found.flip ? Chained(a: s.b, b: s.a) : Chained(a: s.a, b: s.b)
    }
    while let link = next(chain[chain.count - 1].b, true) { chain.append(link) }
    while let link = next(chain[0].a, false) { chain.insert(link, at: 0) }

    if chain.count < 3 || remaining.contains(where: { segs[$0].length > maxLeftOver }) { return nil }
    let first = chain[0]
    let last = chain[chain.count - 1]
    if dist(last.b, first.a) > maxBridge { return nil }

    var ring: [Pt] = [first.a]
    for i in 0..<(chain.count - 1) { ring.append(cornerOf(chain[i], chain[i + 1])) }
    ring.append(last.b)

    let dl = unit(last.b - last.a)
    let df = unit(first.b - first.a)
    if abs(cross(dl, df)) < 0.2 {
        if dot(dl, df) < 0 {
            // The end of a corridor: the two walls come back towards each other. The shorter goes up to the longer.
            let s = dot(first.a - last.b, dl)
            if s > squareSlack { ring.append(last.b + dl * s) }
            else if s < -squareSlack { ring.insert(first.a + df * s, at: 0) }
        }
    } else if let hit = lineIntersection(last.b, dl, first.a, df),
              dot(hit - last.b, dl) > 0, dot(first.a - hit, df) > 0,
              dist(hit, last.b) <= maxBridge, dist(hit, first.a) <= maxBridge {
        // A missing corner: the two walls meet further on.
        ring.append(hit)
    }

    let n = ring.count
    let vertices = ring.enumerated().filter { i, v in
        turnAngle(ring[(i - 1 + n) % n], v, ring[(i + 1) % n]) >= straightTurn
    }.map(\.element)
    if vertices.count < 3 || abs(signedArea(vertices)) < minBridgedArea || !isSimple(vertices) { return nil }
    return vertices
}

/// The outline of the room: vertices in the world, `closed` false when the convex hull is used. `joints`: world
/// points where two aligned walls stay two walls instead of melting into one (the pieces of a split wall).
private func buildOutline(_ segs: [Segment], _ joints: [Pt]) -> (vertices: [Pt], closed: Bool, extra: Int) {
    func hull() -> [Pt] { convexHull(segs.flatMap { [$0.a, $0.b] }) }
    if segs.count < 3 { return (hull(), false, 0) }

    let (chain, closed, extra) = chainWalls(segs)
    if !closed { return (bridgedOutline(segs) ?? hull(), false, extra) }

    let n = chain.count
    let corners = chain.enumerated().map { i, cur in cornerOf(cur, chain[(i + 1) % n]) }

    // Two aligned walls (a wall cut in two) are not a corner.
    let vertices = corners.enumerated().filter { i, v in
        let prev = corners[(i - 1 + n) % n]
        let next = corners[(i + 1) % n]
        return turnAngle(prev, v, next) >= straightTurn || joints.contains { dist($0, v) <= jointTolerance }
    }.map(\.element)
    if vertices.count < 3 { return (hull(), false, extra) }
    return (vertices, true, extra)
}

/// The size of the points seen along the axes after turning them by `-angle`.
private func extents(_ points: [Pt], _ angle: Double) -> (w: Double, h: Double) {
    var minX = Double.infinity
    var maxX = -Double.infinity
    var minY = Double.infinity
    var maxY = -Double.infinity
    for p in points {
        let r = rotate(p, -angle)
        minX = min(minX, r.x)
        maxX = max(maxX, r.x)
        minY = min(minY, r.y)
        maxY = max(maxY, r.y)
    }
    return (maxX - minX, maxY - minY)
}

/// The turn to apply (`rotate(p, -angle)`) so the smallest bounding rectangle is horizontal, long side along x. The
/// directions tried are those of the outline's sides, or `guides` when given: the walls of a room its walls do not
/// close, whose outline (a convex hull) has not their directions.
private func planAngle(_ vertices: [Pt], _ guides: [Segment]?) -> Double {
    let directions: [Pt]
    if let guides, !guides.isEmpty {
        directions = guides.map { $0.b - $0.a }
    } else {
        directions = vertices.enumerated().map { i, v in vertices[(i + 1) % vertices.count] - v }
    }
    var best = (area: Double.infinity, angle: 0.0, w: 0.0, h: 0.0)
    for d in directions {
        if jsHypot(d.x, d.y) < 1e-6 { continue }
        let angle = atan2(d.y, d.x)
        let (w, h) = extents(vertices, angle)
        if w * h < best.area - 1e-9 { best = (w * h, angle, w, h) }
    }
    return best.h > best.w ? best.angle + Double.pi / 2 : best.angle
}

private func classifyShape(_ vertices: [Pt], _ area: Double, _ w: Double, _ h: Double) -> RoomShape {
    let n = vertices.count
    let areaSign = signedArea(vertices)
    // `Math.sign(x) || 1`: zero (and NaN) count as positive.
    let sign: Double = areaSign > 0 ? 1 : (areaSign < 0 ? -1 : 1)
    var reflex = 0
    var right = 0
    for i in 0..<n {
        let p = vertices[(i - 1 + n) % n]
        let v = vertices[i]
        let q = vertices[(i + 1) % n]
        if cross(v - p, q - v) * sign < 0 { reflex += 1 }
        if abs(turnAngle(p, v, q) - Double.pi / 2) <= rightAngleTolerance { right += 1 }
    }

    let rectangularity = w * h > 0 ? area / (w * h) : 0
    if n == 4 && right == 4 && rectangularity > 0.9 {
        return abs(w - h) / max(w, h) < 0.1 ? .square : .rectangular
    }
    if n == 6 && reflex == 1 && right >= 5 { return .lShaped }
    if n >= 8 && reflex >= 2 && right >= n - 1 { return .complex }
    return .irregular
}

private func boundsOf(_ points: [Pt]) -> Bounds {
    guard let first = points.first else { return emptyBounds }
    var b = Bounds(minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)
    for p in points.dropFirst() {
        b.minX = min(b.minX, p.x)
        b.minY = min(b.minY, p.y)
        b.maxX = max(b.maxX, p.x)
        b.maxY = max(b.maxY, p.y)
    }
    return b
}

private func emptyAnalysis(_ kind: SceneKind, _ warnings: [RoomWarning]) -> RoomAnalysis {
    RoomAnalysis(
        empty: true, kind: kind, angle: 0, outline: [], closed: false, walls: [], openings: [], objects: [],
        inventory: [], floorArea: 0, perimeter: 0, ceilingHeight: 0, volume: 0, length: 0, width: 0,
        shape: .unknown, corners: 0, furnitureArea: 0, occupancy: 0, freeArea: 0, bounds: emptyBounds,
        warnings: warnings)
}

/// Orders two category names the way `String.prototype.localeCompare` does for plain ASCII names: letters compare
/// ignoring case first, then a lower-case letter comes before its upper-case twin.
private func localeLess(_ x: String, _ y: String) -> Bool {
    let lx = Array(x.lowercased().unicodeScalars)
    let ly = Array(y.lowercased().unicodeScalars)
    if lx != ly { return lx.lexicographicallyPrecedes(ly) }
    for (a, b) in zip(x.unicodeScalars, y.unicodeScalars) where a != b {
        return a.properties.isLowercase && !b.properties.isLowercase
    }
    return false
}

/// The height of the floor in the scan's frame (ARKit's vertical origin is arbitrary): the median of the bottoms of
/// the walls; with no wall, the bottom of the lowest object (+infinity with neither, like `Math.min()`). An opening's
/// sill is measured from there.
public func roomFloorY(_ room: RoomData) -> Double {
    if !room.walls.isEmpty {
        return median(room.walls.map { centerOf($0.transform).y - $0.dimensions[1] / 2 })
    }
    return room.objects.map { centerOf($0.transform).y - $0.dimensions[1] / 2 }.reduce(Double.infinity) { min($0, $1) }
}

/// Reads a room's layout: outline, dimensions, shape, openings and furniture.
///
/// The walls are chained into a closed polygon (exact area); when the loop has holes, a single gap is bridged, or else
/// the convex hull of the wall ends is used and the room is reported as not closed. The plan is turned so the room's
/// long side is horizontal; wall A is the top-most, then clockwise.
///
/// Outdoors (`kind: .outdoor`) walls that do not close are normal: no warning, no ceiling or volume, and with no wall
/// at all the outline follows the detected objects.
///
/// - Parameters:
///   - angle: fixes the plan's orientation, so a room whose wall was moved does not flip because another side became
///     the longest.
///   - joints: world points where two aligned walls stay two walls (the pieces of a split wall).
public func analyzeRoom(_ room: RoomData, kind: SceneKind = .indoor, angle fixedAngle: Double? = nil, joints: [Pt]? = nil) -> RoomAnalysis {
    let outdoor = kind == .outdoor
    let rawWalls = room.walls.map { (wall: $0, seg: surfaceSegment($0)) }
    let groundOnly = outdoor && rawWalls.isEmpty && !room.objects.isEmpty
    if rawWalls.isEmpty && !groundOnly {
        return emptyAnalysis(kind, [RoomWarning(code: .noWalls)])
    }

    var warnings: [RoomWarning] = []
    let segs = rawWalls.map(\.seg)

    // Heights: floor and ceiling come from the walls, ARKit's vertical origin being arbitrary.
    // With no wall, the floor is the bottom of the lowest object.
    let floorY = roomFloorY(room)
    let ceilingHeight = rawWalls.isEmpty ? 0 : median(rawWalls.map { $0.wall.dimensions[1] })

    let walled = rawWalls.isEmpty ? (vertices: [Pt](), closed: false, extra: 0) : buildOutline(segs, joints ?? [])
    // An open space is not bounded by its walls: its extent is everything the scanner saw.
    var outline = walled
    if outdoor && !walled.closed {
        outline.vertices = convexHull(segs.flatMap { [$0.a, $0.b] } + room.objects.flatMap { footprintCorners($0) })
    }
    if groundOnly {
        warnings.append(RoomWarning(code: .groundOnly))
    } else if !outdoor {
        if rawWalls.count < 3 { warnings.append(RoomWarning(code: .fewWalls)) }
        else if !outline.closed { warnings.append(RoomWarning(code: .openLoop)) }
    }
    if outline.closed && outline.extra > 0 {
        warnings.append(RoomWarning(code: .ignoredWalls, count: outline.extra))
    }

    // A room open on a side is laid out along its walls (longest first), not along its outline, which may be a
    // slanted convex hull.
    let guides: [Segment]? = outline.closed ? nil : segs.filter { $0.length >= minGuideWall }
    let angle = fixedAngle ?? planAngle(outline.vertices, guides)
    func toPlan(_ p: Pt) -> Pt { rotate(p, -angle) }

    var vertices = outline.vertices.map(toPlan)
    if signedArea(vertices) < 0 { vertices.reverse() }

    // Wall A = the top of the plan (then the left-most), the next ones clockwise.
    if outline.closed {
        var first = 0
        var firstKey = (Double.infinity, Double.infinity)
        for k in 0..<vertices.count {
            let m = mid(vertices[k], vertices[(k + 1) % vertices.count])
            if m.y < firstKey.0 - 0.05 || (abs(m.y - firstKey.0) <= 0.05 && m.x < firstKey.1) {
                first = k
                firstKey = (m.y, m.x)
            }
        }
        vertices = Array(vertices[first...]) + Array(vertices[..<first])
    }

    /// The scanned wall nearest to the middle of a-b: its height and id.
    func rawNear(_ a: Pt, _ b: Pt) -> (id: String, height: Double) {
        let m = mid(a, b)
        var best = (d: Double.infinity, id: "", height: ceilingHeight)
        for (i, raw) in rawWalls.enumerated() {
            let d = distToSegment(m, toPlan(raw.seg.a), toPlan(raw.seg.b))
            if d < best.d { best = (d, raw.wall.id.isEmpty ? "wall-\(i)" : raw.wall.id, raw.wall.dimensions[1]) }
        }
        return (best.id, best.height)
    }

    // Two plan walls can have the same scanned wall as neighbour: the second one gets a suffix to stay unique.
    var taken = Set<String>()
    func uniqueId(_ id: String, _ k: Int) -> String {
        let base = id.isEmpty ? "wall-\(k)" : id
        var candidate = base
        var n = 2
        while taken.contains(candidate) {
            candidate = "\(base)#\(n)"
            n += 1
        }
        taken.insert(candidate)
        return candidate
    }

    let walls: [PlanWall]
    if outline.closed {
        walls = vertices.enumerated().map { k, a in
            let b = vertices[(k + 1) % vertices.count]
            let near = rawNear(a, b)
            return PlanWall(id: uniqueId(near.id, k), letter: wallLetter(k), a: a, b: b, length: dist(a, b), height: near.height)
        }
    } else {
        walls = rawWalls.enumerated().map { k, raw in
            PlanWall(
                id: uniqueId(raw.wall.id.isEmpty ? "wall-\(k)" : raw.wall.id, k), letter: wallLetter(k),
                a: toPlan(raw.seg.a), b: toPlan(raw.seg.b), length: raw.seg.length, height: raw.wall.dimensions[1])
        }
    }

    let floorArea = abs(signedArea(vertices))
    let perimeter = polygonPerimeter(vertices)
    let (length, width) = extents(vertices, 0)
    // Joints are not corners: neither the shape nor the corner count includes them.
    let jointsPlan = (joints ?? []).map(toPlan)
    let cornerPts = jointsPlan.isEmpty ? vertices : vertices.filter { v in !jointsPlan.contains { dist($0, v) <= jointTolerance } }
    let shape: RoomShape = outline.closed
        ? classifyShape(cornerPts.count >= 3 ? cornerPts : vertices, floorArea, length, width)
        : .unknown

    func nearestWall(_ p: Pt) -> (wall: PlanWall, d: Double)? {
        var best: (wall: PlanWall, d: Double)?
        for wall in walls {
            let d = distToSegment(p, wall.a, wall.b)
            if best == nil || d < best!.d { best = (wall, d) }
        }
        return best
    }

    func openingsOf(_ surfaces: [Surface], _ kind: OpeningKind) -> [PlanOpening] {
        surfaces.enumerated().map { i, s in
            let seg = surfaceSegment(s)
            let a = toPlan(seg.a)
            let b = toPlan(seg.b)
            let near = nearestWall(mid(a, b))
            return PlanOpening(
                id: s.id.isEmpty ? "\(kind.rawValue)-\(i)" : s.id,
                kind: kind,
                a: a,
                b: b,
                width: s.dimensions[0],
                height: s.dimensions[1],
                sill: max(0, centerOf(s.transform).y - s.dimensions[1] / 2 - floorY),
                wall: near.flatMap { $0.d <= openingReach ? $0.wall.letter : nil })
        }
    }

    let openings = openingsOf(room.doors, .door) + openingsOf(room.windows, .window) + openingsOf(room.openings, .opening)

    let centroid = Pt(
        x: vertices.reduce(0) { $0 + $1.x } / Double(vertices.count),
        y: vertices.reduce(0) { $0 + $1.y } / Double(vertices.count))

    let objects: [PlanObject] = room.objects.enumerated().map { i, o in
        let corners = footprintCorners(o).map(toPlan)
        let c = centerOf(o.transform)
        let center = toPlan(Pt(x: c.x, y: c.z))
        let base = max(0, c.y - o.dimensions[1] / 2 - floorY)

        var wall: String?
        var placement = Placement.freeStanding
        var near: (wall: PlanWall, d: Double)?
        for corner in corners {
            if let n = nearestWall(corner), near == nil || n.d < near!.d { near = n }
        }
        if let near, near.d <= againstWall {
            placement = .againstWall
            wall = near.wall.letter
        } else if dist(center, centroid) <= centralRadius {
            placement = .central
        }

        return PlanObject(
            id: o.id.isEmpty ? "object-\(i)" : o.id,
            category: o.category,
            corners: corners,
            center: center,
            width: o.dimensions[0],
            depth: o.dimensions[2],
            height: o.dimensions[1],
            base: base,
            footprint: o.dimensions[0] * o.dimensions[2],
            floorStanding: base <= floorStandingMaxBase,
            placement: placement,
            wall: wall)
    }

    // Count per category, in order of first appearance, then the most frequent first (ties by name).
    var counts: [(category: String, count: Int)] = []
    for o in objects {
        if let i = counts.firstIndex(where: { $0.category == o.category }) { counts[i].count += 1 }
        else { counts.append((o.category, 1)) }
    }
    let inventory = counts.enumerated().sorted { x, y in
        if x.element.count != y.element.count { return x.element.count > y.element.count }
        if x.element.category != y.element.category { return localeLess(x.element.category, y.element.category) }
        return x.offset < y.offset
    }.map { InventoryLine(category: $0.element.category, count: $0.element.count) }

    let furnitureArea = objects.filter(\.floorStanding).reduce(0) { $0 + $1.footprint }

    return RoomAnalysis(
        empty: false,
        kind: kind,
        angle: angle,
        outline: vertices,
        closed: outline.closed,
        walls: walls,
        openings: openings,
        objects: objects,
        inventory: inventory,
        floorArea: floorArea,
        perimeter: perimeter,
        ceilingHeight: outdoor ? 0 : ceilingHeight,
        volume: outdoor ? 0 : floorArea * ceilingHeight,
        length: length,
        width: width,
        shape: shape,
        corners: outline.closed ? cornerPts.count : 0,
        furnitureArea: furnitureArea,
        occupancy: floorArea > 0 ? min(1, furnitureArea / floorArea) : 0,
        freeArea: max(0, floorArea - furnitureArea),
        bounds: boundsOf(vertices + objects.flatMap(\.corners) + openings.flatMap { [$0.a, $0.b] }),
        warnings: warnings)
}
