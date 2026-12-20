import Foundation

/// A cell of a CSV row: quoted when it holds a comma, a quote or a line break (quotes doubled).
private func csv(_ value: String) -> String {
    value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" })
        ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
}

/// Space left between two neighbouring rooms of a group export, in metres.
let groupRoomGap = 1.0

/// The files of a group of rooms, in one frame: `group.stl` (everything, for a quick look), a folder
/// `rooms/<n>-<name>/` per room with the same files as a single-room export (`room.stl`, `walls.stl`, …,
/// `furniture/…`), and `manifest.csv` (`file,room,group,category,` then the bounding box in mm, one row per file).
///
/// **Layout.** The rooms of a HomeSkan group are separate scans with no known position between them, so they are laid
/// out side by side, in list order, along X (the long side of each room already runs along X). In plan metres, each
/// room's solids (walls, slabs, furniture, with the wall thickness) are translated so that:
/// - its minimum X is 1 m after the maximum X of the previous room (the first room starts at X = 0);
/// - the middle of its Z range (min + max, halved) is at Z = 0;
/// - Y is untouched: every floor stays at Y = 0.
///
/// Then ONE change of frame (metres → millimetres, centred on the origin in X and Z) serves the whole group, so the
/// rooms keep their relative positions and the gaps are exactly 1000 mm. Rooms with nothing usable (no solid) are
/// skipped but keep their index in the numbering (`rooms/1-…`, `rooms/3-…`), and do not take any room on the line.
/// `options.extra` is ignored: those volumes belong to one room, not to a group. Returns no file when no room has solids.
///
/// - Parameter rooms: the rooms in order, with the name that gives their folder (`exportName`) and their analysis.
public func groupStlFiles(_ rooms: [(name: String, analysis: RoomAnalysis)], options: StlOptions = StlOptions()) -> [ExportFile] {
    var ownOptions = options
    ownOptions.extra = []

    var placed: [StlSolid] = []
    var roomOf: [Int] = []
    var nextX = 0.0
    for (index, room) in rooms.enumerated() {
        var solids = planSolids(room.analysis, options: ownOptions)
        if solids.isEmpty { continue }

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
        let dx = nextX - minX
        let dz = -(minZ + maxZ) / 2
        for i in solids.indices {
            solids[i].triangles = solids[i].triangles.map { t in
                func move(_ v: Vec3) -> Vec3 { Vec3(v.x + dx, v.y, v.z + dz) }
                return Triangle(move(t.a), move(t.b), move(t.c))
            }
        }
        nextX = maxX + dx + groupRoomGap
        placed.append(contentsOf: solids)
        roomOf.append(contentsOf: Array(repeating: index, count: solids.count))
    }
    if placed.isEmpty { return [] }

    // One centring for the whole group: the rooms keep their places relative to each other.
    let solids = toExportFrame(placed)

    var specs: [(spec: FileSpec, room: String)] = [
        (FileSpec(path: "group.stl", group: "all", category: "", triangles: solids.flatMap(\.triangles)), "")
    ]
    for (index, room) in rooms.enumerated() {
        let own = solids.indices.filter { roomOf[$0] == index }.map { solids[$0] }
        if own.isEmpty { continue }
        let folder = "rooms/\(index + 1)-\(exportName(room.name))/"
        for spec in fileSpecs(own, prefix: folder) { specs.append((spec, room.name)) }
    }

    var manifest = "file,room,group,category,\(manifestBox)"
    for (spec, room) in specs {
        manifest += "\n" + ([spec.path, csv(room), spec.group, spec.category] + boxColumns(spec.triangles)).joined(separator: ",")
    }
    return specs.map { encodeSpec($0.spec) } + [ExportFile(path: "manifest.csv", data: Data((manifest + "\n").utf8))]
}
