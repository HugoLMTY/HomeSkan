import Foundation
import XCTest
@testable import HomeSkanKit

// MARK: - Helpers shared by the STL tests

let demoRoomNames = ["demo-living-room", "demo-studio", "demo-hall", "demo-terrace"]

/// The analysis HomeSku's analyzer gave for a demo room (written by tools/golden/stl.ts).
func stlAnalysis(_ name: String) throws -> RoomAnalysis {
    try JSONDecoder().decode(RoomAnalysis.self, from: fixture("stl/\(name)/analysis.json"))
}

func utf8(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

/// The triangles of a text STL.
func parseStl(_ text: String) -> [Triangle] {
    var points: [Vec3] = []
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: " ", omittingEmptySubsequences: true)
        if parts.count == 4, parts[0] == "vertex" {
            points.append(Vec3(Double(parts[1])!, Double(parts[2])!, Double(parts[3])!))
        }
    }
    return stride(from: 0, to: points.count - 2, by: 3).map { Triangle(points[$0], points[$0 + 1], points[$0 + 2]) }
}

struct Box {
    var min: Vec3
    var max: Vec3
    var size: Vec3 { Vec3(max.x - min.x, max.y - min.y, max.z - min.z) }
}

func box(_ triangles: [Triangle]) -> Box {
    let b = bounds(triangles)
    return Box(min: b.min, max: b.max)
}

private struct Key: Hashable {
    var x: Int, y: Int, z: Int
    init(_ v: Vec3) {
        x = Int((v.x * 1000).rounded())
        y = Int((v.y * 1000).rounded())
        z = Int((v.z * 1000).rounded())
    }
}

private struct Edge: Hashable {
    var p: Key, q: Key
}

/// Closed and oriented: every edge is walked once in each direction (a manifold without boundary). Returns the number of faulty edges.
func openEdges(_ triangles: [Triangle]) -> Int {
    var directed: [Edge: Int] = [:]
    for t in triangles {
        for (p, q) in [(t.a, t.b), (t.b, t.c), (t.c, t.a)] { directed[Edge(p: Key(p), q: Key(q)), default: 0] += 1 }
    }
    var open = 0
    for (edge, count) in directed where count != 1 || directed[Edge(p: edge.q, q: edge.p)] != 1 { open += 1 }
    return open
}

/// Signed volume: positive when the normals point outwards.
func signedVolume(_ triangles: [Triangle]) -> Double {
    triangles.reduce(0) { sum, t in
        let (a, b, c) = (t.a, t.b, t.c)
        return sum + (a.x * (b.y * c.z - b.z * c.y) - a.y * (b.x * c.z - b.z * c.x) + a.z * (b.x * c.y - b.y * c.x)) / 6
    }
}

func solids(_ all: [StlSolid], _ group: SolidGroup) -> [StlSolid] { all.filter { $0.group == group } }

func XCTAssertNear(_ actual: Double, _ expected: Double, _ tolerance: Double, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(abs(actual - expected) <= tolerance, "\(what): got \(actual), expected \(expected) ± \(tolerance)", file: file, line: line)
}

// MARK: - Tests

final class StlExportTests: XCTestCase {
    /// The heart of the port: same files, same order, same bytes as HomeSku's TypeScript.
    func testFilesAreByteIdenticalToTheTypeScriptExport() throws {
        for name in demoRoomNames {
            let analysis = try stlAnalysis(name)
            let files = roomStlFiles(analysis)
            let order = try JSONDecoder().decode([String].self, from: fixture("stl/\(name)/order.json"))
            XCTAssertEqual(files.map(\.path), order, name)
            for file in files {
                let expected = try fixture("stl/\(name)/files/\(file.path)")
                XCTAssertEqual(file.data.count, expected.count, "\(name)/\(file.path) size")
                XCTAssertTrue(file.data == expected, "\(name)/\(file.path) differs from the TypeScript output")
            }
        }
    }

    func testAConcavePolygonExtrudesIntoAClosedSolidWithTheRightVolume() {
        let l = [Pt(x: 0, y: 0), Pt(x: 2, y: 0), Pt(x: 2, y: 1), Pt(x: 1, y: 1), Pt(x: 1, y: 2), Pt(x: 0, y: 2)]
        for ring in [l, Array(l.reversed())] {
            let solid = prism(ring, 0, 1)
            XCTAssertEqual(openEdges(solid), 0)
            XCTAssertNear(signedVolume(solid), 3, 1e-9, "volume of the L")
        }
        XCTAssertEqual(prism(l, 1, 1), [])
        XCTAssertEqual(prism(Array(l.prefix(2)), 0, 1), [])
    }

    func testEveryVolumeOfEveryDemoRoomIsClosedWithOutwardNormals() throws {
        for name in demoRoomNames {
            let all = buildSolids(try stlAnalysis(name))
            XCTAssertGreaterThan(all.count, 5, name)
            for s in all {
                XCTAssertEqual(openEdges(s.triangles), 0, "\(name): \(s.name) has open edges")
                XCTAssertGreaterThan(signedVolume(s.triangles), 0, "\(name): \(s.name) points inward")
            }
        }
    }

    func testTheLivingRoomComesOutInMillimetresFloorAtZeroCentredOnTheOrigin() throws {
        let all = buildSolids(try stlAnalysis("demo-living-room"))

        let floor = box(solids(all, .floor).flatMap(\.triangles))
        XCTAssertNear(floor.size.x, 5200, 60, "floor length")
        XCTAssertNear(floor.size.z, 3800, 60, "floor width")
        XCTAssertNear(floor.min.y, -100, 0.01, "floor underside")
        XCTAssertNear(floor.max.y, 0, 0.01, "floor top")

        let ceiling = box(solids(all, .ceiling).flatMap(\.triangles))
        XCTAssertNear(ceiling.min.y, 2500, 0.01, "ceiling underside")
        XCTAssertNear(ceiling.max.y, 2600, 0.01, "ceiling top")

        // Walls are added outwards: the inside keeps its measured size.
        let walls = box(solids(all, .walls).flatMap(\.triangles))
        XCTAssertNear(walls.size.x, 5200 + 200, 60, "outside length")
        XCTAssertNear(walls.size.z, 3800 + 200, 60, "outside width")
        XCTAssertNear(walls.min.y, 0, 0.01, "wall base")
        XCTAssertNear(walls.max.y, 2500, 0.01, "wall top")

        let everything = box(all.flatMap(\.triangles))
        XCTAssertNear((everything.min.x + everything.max.x) / 2, 0, 1, "centred in X")
        XCTAssertNear((everything.min.z + everything.max.z) / 2, 0, 1, "centred in Z")
        // The plan puts the long side along X.
        XCTAssertGreaterThan(everything.size.x, everything.size.z)
    }

    func testFurnitureKeepsItsMeasuredSizeOnePiecePerSolid() throws {
        let pieces = solids(buildSolids(try stlAnalysis("demo-living-room")), .furniture)
        XCTAssertEqual(pieces.count, 8)

        let table = try XCTUnwrap(pieces.first { $0.name == "table-1" })
        XCTAssertEqual(table.category, "table")
        let size = box(table.triangles).size
        XCTAssertEqual([size.x, size.y, size.z].map { Int($0.rounded()) }.sorted(), [740, 800, 1400])

        XCTAssertEqual(pieces.filter { $0.category == "chair" }.map(\.name), ["chair-1", "chair-2", "chair-3", "chair-4"])
        // The television is hung: it does not touch the floor.
        let tv = try XCTUnwrap(pieces.first { $0.category == "television" })
        XCTAssertNear(box(tv.triangles).min.y, 900, 0.01, "television base")
    }

    func testDoorsAndWindowsArePanesInsideTheWallEmptyOpeningsHaveNoVolume() throws {
        let living = buildSolids(try stlAnalysis("demo-living-room"))
        XCTAssertEqual(solids(living, .doors).count, 1)
        XCTAssertEqual(solids(living, .windows).count, 3)

        let studio = buildSolids(try stlAnalysis("demo-studio"))
        XCTAssertEqual(solids(studio, .doors).count, 1)
        XCTAssertEqual(solids(studio, .windows).count, 2)
        XCTAssertFalse(studio.contains { $0.name.contains("opening") })

        // A door leaves a gap in the wall: the wall has more pieces than sides.
        XCTAssertGreaterThan(solids(living, .walls).count, 4)
        let door = box(solids(living, .doors)[0].triangles)
        XCTAssertNear(min(door.size.x, door.size.y, door.size.z), 40, 1, "pane thickness")
        XCTAssertNear(door.min.y, 0, 0.01, "door sill")
    }

    func testTheFloorOfAnLShapedRoomCoversExactlyItsArea() throws {
        let analysis = try stlAnalysis("demo-studio")
        let floor = try XCTUnwrap(solids(buildSolids(analysis), .floor).first)
        var top = 0.0
        for t in floor.triangles where t.a.y == 0 && t.b.y == 0 && t.c.y == 0 {
            top += abs((t.b.x - t.a.x) * (t.c.z - t.a.z) - (t.c.x - t.a.x) * (t.b.z - t.a.z)) / 2
        }
        XCTAssertNear(top / 1e6, analysis.floorArea, 0.01, "floor area")
    }

    func testAnOpenTerraceHasNoCeilingAndItsSingleWallIsOutsideTheFloor() throws {
        let all = buildSolids(try stlAnalysis("demo-terrace"))
        XCTAssertEqual(solids(all, .ceiling).count, 0)
        XCTAssertEqual(solids(all, .floor).count, 1)
        for s in all { XCTAssertEqual(openEdges(s.triangles), 0, s.name) }

        let floor = box(solids(all, .floor).flatMap(\.triangles))
        let walls = box(solids(all, .walls).flatMap(\.triangles))
        // The front is the edge of the floor, and the thickness is put on the other side, outwards.
        func outside(_ a: Vec3, _ b: Vec3) -> Bool {
            abs(a.x - b.x) > 50 || abs(a.z - b.z) > 50
        }
        XCTAssertTrue(outside(walls.min, floor.min) || outside(walls.max, floor.max))
        XCTAssertNear(walls.size.y, 2600, 0.01, "wall height")
    }

    func testWithoutAnyWallOutdoorsExportsTheGroundAndTheFurniture() throws {
        var analysis = try stlAnalysis("demo-terrace")
        analysis.walls = []
        analysis.openings = []
        let all = buildSolids(analysis)
        XCTAssertEqual(Set(all.map { $0.group.rawValue }), ["floor", "furniture"])
        for s in all { XCTAssertEqual(openEdges(s.triangles), 0, s.name) }
    }

    func testAnEmptyAnalysisExportsNothing() throws {
        var analysis = try stlAnalysis("demo-living-room")
        analysis.empty = true
        XCTAssertEqual(buildSolids(analysis), [])
        XCTAssertEqual(roomStlFiles(analysis), [])
    }

    func testAsciiStlFollowsTheLayoutOfTheExampleFiles() throws {
        let square = [Pt(x: 0, y: 0), Pt(x: 1, y: 0), Pt(x: 1, y: 1), Pt(x: 0, y: 1)]
        func mm(_ v: Vec3) -> Vec3 { Vec3(v.x * 1000, v.y * 1000, v.z * 1000) }
        let triangles = prism(square, 0, 1).map { Triangle(mm($0.a), mm($0.b), mm($0.c)) }
        let text = toAsciiStl("cube", triangles)
        let lines = text.components(separatedBy: "\n")

        XCTAssertEqual(lines.first, "solid cube")
        XCTAssertEqual(lines[lines.count - 2], "endsolid cube")
        XCTAssertEqual(lines.last, "")
        XCTAssertEqual(lines.filter { $0.hasPrefix("  facet normal") }.count, 12)
        XCTAssertEqual(lines.filter { $0.trimmingCharacters(in: .whitespaces) == "outer loop" }.count, 12)
        XCTAssertEqual(lines.filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("vertex") }.count, 36)

        // Same layout as MeshLab: two-digit exponent, one column for the sign.
        let vertex = try NSRegularExpression(pattern: #"^ {6}vertex {2}[ -]\d\.\d{6}e[+-]\d{2} [ -]\d\.\d{6}e[+-]\d{2} [ -]\d\.\d{6}e[+-]\d{2}$"#)
        for line in lines where line.contains("vertex") {
            XCTAssertEqual(vertex.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line)), 1, line)
        }
        for line in lines where line.contains("facet normal") {
            let n = line.replacingOccurrences(of: "  facet normal", with: "").split(separator: " ").map { Double($0)! }
            XCTAssertNear((n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).squareRoot(), 1, 1e-6, "unit normal")
        }
    }

    func testNumbersPrintLikeJavaScript() {
        XCTAssertEqual(formatE(0), " 0.000000e+00")
        XCTAssertEqual(formatE(-0.0), " 0.000000e+00")
        XCTAssertEqual(formatE(-0.9362806), "-9.362806e-01")
        XCTAssertEqual(formatE(1234.5678), " 1.234568e+03")
        XCTAssertEqual(formatE(1e-7), " 1.000000e-07")
        XCTAssertEqual(formatE(12345675), " 1.234568e+07")  // an exact tie: JavaScript rounds the magnitude up
        XCTAssertEqual(formatE(-12345675), "-1.234568e+07")
        XCTAssertEqual(formatE(0.00048828125), " 4.882813e-04")
        XCTAssertEqual(toFixed1(0), "0.0")
        XCTAssertEqual(toFixed1(-0.0), "0.0")
        XCTAssertEqual(toFixed1(-0.04), "-0.0")
        XCTAssertEqual(toFixed1(2.25), "2.3")
        XCTAssertEqual(toFixed1(-2.25), "-2.3")
        XCTAssertEqual(toFixed1(2.75), "2.8")
        XCTAssertEqual(toFixed1(-3100), "-3100.0")
        XCTAssertEqual(toFixed1(1.05), "1.1")  // 1.05 is 1.0500000000000000444: above the tie
    }

    func testTheExportIsASetOfFilesWithAManifestAndRoomStlHoldsEverything() throws {
        let files = roomStlFiles(try stlAnalysis("demo-living-room"))
        let paths = files.map(\.path)
        for expected in ["room.stl", "walls.stl", "floor.stl", "ceiling.stl", "doors.stl", "windows.stl", "manifest.csv", "furniture/table-1.stl", "furniture/sofa-1.stl"] {
            XCTAssertTrue(paths.contains(expected), expected)
        }
        XCTAssertEqual(paths.filter { $0.hasPrefix("furniture/") }.count, 8)
        XCTAssertEqual(Set(paths).count, paths.count)

        func text(_ path: String) -> String { utf8(files.first { $0.path == path }!.data) }
        func facets(_ path: String) -> Int { text(path).components(separatedBy: "facet normal").count - 1 }
        let parts = paths.filter { $0.hasSuffix(".stl") && $0 != "room.stl" }
        XCTAssertEqual(facets("room.stl"), parts.reduce(0) { $0 + facets($1) })
        XCTAssertTrue(text("furniture/table-1.stl").hasPrefix("solid table-1\n"))

        let rows = text("manifest.csv").split(separator: "\n").map(String.init)
        XCTAssertEqual(rows[0], "file,group,category,min_x_mm,min_y_mm,min_z_mm,max_x_mm,max_y_mm,max_z_mm")
        XCTAssertEqual(rows.count - 1, paths.count - 1)
        let table = try XCTUnwrap(rows.first { $0.hasPrefix("furniture/table-1.stl") }).split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(table[1], "furniture")
        XCTAssertEqual(table[2], "table")
        XCTAssertNear(Double(table[7])! - Double(table[4])!, 740, 0.2, "table height in the manifest")
    }

    func testExportNamesMatchTheTypeScriptOnes() throws {
        struct Case: Decodable { let input: String; let output: String }
        let cases = try JSONDecoder().decode([Case].self, from: fixture("stl/export-names.json"))
        XCTAssertGreaterThan(cases.count, 20)
        for c in cases { XCTAssertEqual(exportName(c.input), c.output, "exportName(\(c.input.debugDescription))") }
        // The cases of HomeSku's own test.
        XCTAssertEqual(exportName("Salon d’été"), "salon-d-ete")
        XCTAssertEqual(exportName(""), "room")
    }

    func testWallPanelsCutOpeningsAndKeepAMarginAtTheEnds() throws {
        let analysis = try stlAnalysis("demo-living-room")
        let panels = wallPanels(analysis)
        XCTAssertEqual(panels.count, analysis.walls.count)
        for panel in panels {
            // The pieces tile the wall: their surface is the wall minus the cut-outs, never more than the wall.
            let area = panel.quads.reduce(0) { $0 + ($1.u1 - $1.u0) * ($1.v1 - $1.v0) }
            XCTAssertLessThanOrEqual(area, panel.length * panel.height + 1e-9)
            for h in panel.holes {
                XCTAssertGreaterThanOrEqual(h.u0, 0.02)
                XCTAssertLessThanOrEqual(h.u1, panel.length - 0.02 + 1e-9)
            }
        }
        XCTAssertTrue(panels.contains { !$0.holes.isEmpty })
        // Walls run clockwise: the inside is on the right of a→b.
        let n = inwardNormal(Pt(x: 0, y: 0), Pt(x: 1, y: 0))
        XCTAssertEqual(n, Pt(x: -0.0, y: 1))
    }
}
