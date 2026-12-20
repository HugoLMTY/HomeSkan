import Foundation

// Exports a group of room scans as a HomeSku "place file" (`<name>.homesku.json`, format `seedar-place`, version 1), which
// HomeSku imports as a new place. Ported from `src/lib/place/place-file.ts`, `layout.ts` (placeNext), `scan-props.ts` and the
// parts of `props.ts` / `overrides.ts` they use. Only what a NEW scan arriving in a place needs is ported: its placement, and
// the props and overrides its tags and RoomPlan stairs give (HomeSku's `applyReport`, new-scan branch).

/// The size of a placed object in metres (HomeSku's `PropSize`).
struct PlaceFilePropSize: Codable, Equatable {
    var w: Double
    var d: Double
    var h: Double
}

/// A staircase's shape (HomeSku's `StairSpec`, reduced to what a scanned staircase uses).
struct PlaceFileStairSpec: Codable, Equatable {
    var shape: String
    var turn: String
}

/// An object placed in the room (HomeSku's `Prop`, without the fields only the editor sets).
struct PlaceFileProp: Codable, Equatable {
    var id: String
    var type: String
    var x: Double
    var z: Double
    var rotation: Double
    var size: PlaceFilePropSize?
    var stair: PlaceFileStairSpec?
}

/// What was changed on an element (HomeSku's `ElementOverride`); a scan only ever removes a scanned staircase.
struct PlaceFileOverride: Codable, Equatable {
    var deleted: Bool?
}

/// Where the scan sits in the place (HomeSku's `ScanPlacement`).
struct PlaceFilePlacement: Codable, Equatable {
    var x: Double
    var z: Double
    var rotation: Int
}

/// A scan as it goes in the file (HomeSku's `PlaceScan` after `scanForFile`): no `mapId`, `draft`, `delivery`, and no
/// `groupId` (HomeSkan's own grouping).
struct PlaceFileScan: Encodable {
    var id: String
    var name: String
    var capturedAt: String
    var source: String
    var kind: SceneKind
    var room: RoomData
    var geo: ScanGeo?
    var previous: RoomData?
    var placement: PlaceFilePlacement
    var overrides: [String: PlaceFileOverride]
    var props: [PlaceFileProp]
    var updatedAt: String
}

private struct PlaceFilePlace: Encodable {
    var name: String
    var createdAt: String
    var updatedAt: String
    var floors: [String]
    var scans: [PlaceFileScan]
}

private struct PlaceFileDocument: Encodable {
    var format: String
    var version: Int
    var exportedAt: String
    var places: [PlaceFilePlace]
}

// MARK: - Catalogue (only what a scan can produce)

private let placeFileMaxId = 64
private let placeFileMaxProps = 500
private let placeFileStairsType = "stairs"
private let placeFileGap = 1.5
private let placeFileMinDimension = 0.05
private let placeFileMaxDimension = 30.0

/// The floor-mounted catalogue entries a tag can name, with their catalogue sizes (`props.ts`), plus the stairs.
private let placeFileCatalogue: [String: PlaceFilePropSize] = [
    "floor-lamp": PlaceFilePropSize(w: 0.35, d: 0.35, h: 1.6),
    "plant": PlaceFilePropSize(w: 0.55, d: 0.55, h: 0.85),
    "rug": PlaceFilePropSize(w: 2.0, d: 1.4, h: 0.02),
]

/// `Math.round`: halves go up (Swift's `rounded()` sends them away from zero, which differs for negatives).
private func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

/// Centimetres (`round` in layout.ts, `cm` in scan-props.ts).
private func placeFileCm(_ v: Double) -> Double { jsRound(v * 100) / 100 }

/// An angle in degrees brought into [0, 360), to a tenth (`turned` in props.ts).
private func placeFileTurned(_ deg: Double) -> Double {
    let wrapped = jsRound(((deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)) * 10) / 10
    return wrapped >= 360 ? 0 : wrapped
}

/// A size bounded to 5 cm...30 m and rounded to the centimetre (`normalizePropSize`); `nil` when a number is not finite.
private func placeFileNormalizedSize(w: Double, d: Double, h: Double) -> PlaceFilePropSize? {
    guard w.isFinite, d.isFinite, h.isFinite else { return nil }
    func fit(_ n: Double) -> Double { min(placeFileMaxDimension, max(placeFileMinDimension, jsRound(n * 100) / 100)) }
    return PlaceFilePropSize(w: fit(w), d: fit(d), h: fit(h))
}

/// An id made of a prefix and the safe characters of the source id, cut to the maximum length (`safeId`).
private func placeFileSafeId(_ prefix: String, _ id: String) -> String {
    let safe = id.unicodeScalars.filter {
        ($0.value >= 48 && $0.value <= 57) || ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) || $0 == "_" || $0 == "-"
    }
    return String((prefix + String(String.UnicodeScalarView(safe))).prefix(placeFileMaxId))
}

/// The angle (degrees, from +x towards +z) of a world vector (x, z).
private func placeFileRotation(_ x: Double, _ z: Double) -> Double { placeFileTurned(atan2(z, x) * 180 / Double.pi) }

/// The placed object of a tag, or `nil` when its type is not one a tag can place. The aimed point is on the front face:
/// the object sits behind it by half its depth and faces the phone. Two ends mean the object takes that width.
private func placeFileProp(fromTag tag: ScanTag) -> PlaceFileProp? {
    guard let size = placeFileCatalogue[tag.type] else { return nil }
    var away = Pt(x: tag.look[0], y: tag.look[1])
    var front = Pt(x: tag.at[0], y: tag.at[2])
    var width = size.w
    if let end = tag.end {
        let ex = end[0] - tag.at[0]
        let ez = end[2] - tag.at[2]
        let length = jsHypot(ex, ez)
        if length > 0.05 {
            let n = Pt(x: -ez / length, y: ex / length)
            away = n.x * tag.look[0] + n.y * tag.look[1] >= 0 ? n : Pt(x: -n.x, y: -n.y)
            front = Pt(x: (tag.at[0] + end[0]) / 2, y: (tag.at[2] + end[2]) / 2)
            width = length
        }
    }
    let norm = jsHypot(away.x, away.y)
    if norm < 1e-6 { return nil }
    away = Pt(x: away.x / norm, y: away.y / norm)
    let half = size.d / 2
    var prop = PlaceFileProp(
        id: placeFileSafeId("tag-", tag.id), type: tag.type,
        x: placeFileCm(front.x + away.x * half), z: placeFileCm(front.y + away.y * half),
        rotation: placeFileRotation(-away.x, -away.y))
    if let fitted = placeFileNormalizedSize(w: width, d: size.d, h: size.h), abs(fitted.w - size.w) >= 0.01 {
        prop.size = fitted
    }
    return prop
}

/// The straight staircase of a RoomPlan `stairs` box: the flight runs along the long side, and climbs the box's height.
private func placeFileStairs(from o: RoomObject) -> PlaceFileProp {
    let w = o.dimensions[0], h = o.dimensions[1], d = o.dimensions[2]
    let c = centerOf(o.transform)
    let alongZ = d >= w
    let axis = alongZ ? planAxisZ(o.transform) : planAxisX(o.transform)
    let size = placeFileNormalizedSize(w: alongZ ? w : d, d: alongZ ? d : w, h: h) ?? PlaceFilePropSize(w: 1, d: 3, h: 2.5)
    return PlaceFileProp(
        id: placeFileSafeId("stairs-", o.id), type: placeFileStairsType,
        x: placeFileCm(c.x), z: placeFileCm(c.z), rotation: placeFileRotation(axis.x, axis.y),
        size: size, stair: PlaceFileStairSpec(shape: "straight", turn: "right"))
}

/// The props a new scan brings (tags first, then scanned stairs, up to the maximum) and the overrides that remove those
/// scanned stairs from the room (`scanProps(room, [], {})`).
private func placeFileScanProps(_ room: RoomData) -> (props: [PlaceFileProp], overrides: [String: PlaceFileOverride]) {
    var props: [PlaceFileProp] = []
    var overrides: [String: PlaceFileOverride] = [:]
    var have = Set<String>()
    func keep(_ prop: PlaceFileProp?) -> Bool {
        guard let prop, !have.contains(prop.id), props.count < placeFileMaxProps else { return false }
        have.insert(prop.id)
        props.append(prop)
        return true
    }
    for tag in room.tags ?? [] { _ = keep(placeFileProp(fromTag: tag)) }
    for o in room.objects where o.category == placeFileStairsType {
        let key = "object:\(o.id)"
        if overrides[key]?.deleted == true { continue }
        if keep(placeFileStairs(from: o)) { overrides[key] = PlaceFileOverride(deleted: true) }
    }
    return (props, overrides)
}

/// Where a new scan goes: right of those already placed, `gap` apart, centred on the X axis (`placeNext`).
private func placeFileNext(_ existing: [(placement: PlaceFilePlacement, bounds: Bounds)], _ bounds: Bounds) -> PlaceFilePlacement {
    if existing.isEmpty { return PlaceFilePlacement(x: 0, z: 0, rotation: 0) }
    func width(_ b: Bounds, _ rotation: Int) -> Double {
        // A quarter turn swaps width and depth.
        rotation == 90 || rotation == 270 ? b.maxY - b.minY : b.maxX - b.minX
    }
    let rightEdge = existing.map { $0.placement.x + width($0.bounds, $0.placement.rotation) / 2 }.max() ?? 0
    return PlaceFilePlacement(x: placeFileCm(rightEdge + placeFileGap + width(bounds, 0) / 2), z: 0, rotation: 0)
}

// MARK: - Public API

/// The JSON of a HomeSku place file holding ONE place with these scans, in list order. Each scan is what HomeSku would
/// build for a new scan arriving in the place: placed to the right of the previous ones, with its tags and stairs turned
/// into placed objects. The phone-only fields (`mapId`, `draft`, `delivery`, `groupId`) are left out, as HomeSku's
/// `scanForFile` does for the first three.
public func placeFileData(name: String, scans: [RoomScan], exportedAt: String) throws -> Data {
    var placed: [PlaceFileScan] = []
    var placedBounds: [(placement: PlaceFilePlacement, bounds: Bounds)] = []
    for scan in scans {
        let bounds = analyzeRoom(scan.room, kind: scan.kind).bounds
        let placement = placeFileNext(placedBounds, bounds)
        let extras = placeFileScanProps(scan.room)
        placed.append(PlaceFileScan(
            id: scan.id, name: scan.name, capturedAt: scan.capturedAt, source: scan.source, kind: scan.kind, room: scan.room,
            geo: scan.geo, previous: scan.previous, placement: placement, overrides: extras.overrides, props: extras.props,
            updatedAt: exportedAt))
        placedBounds.append((placement, bounds))
    }
    // ISO dates sort as text, like HomeSku's `sort()`.
    let createdAt = scans.map(\.capturedAt).min() ?? exportedAt
    let document = PlaceFileDocument(
        format: "seedar-place", version: 1, exportedAt: exportedAt,
        places: [PlaceFilePlace(name: name, createdAt: createdAt, updatedAt: exportedAt, floors: [], scans: placed)])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(document)
}

/// The file name of a place file for this place name: `Salon d'été` → `salon-d-ete.homesku.json`.
public func placeFileName(_ name: String) -> String {
    (name.isEmpty ? exportName("place") : exportName(name)) + ".homesku.json"
}
