import Foundation
import XCTest
@testable import HomeSkanKit

/// Loads a room fixture and reads it.
private func room(_ name: String) throws -> RoomFixture {
    try JSONDecoder().decode(RoomFixture.self, from: fixture("rooms/\(name).json"))
}

private func analysis(_ name: String) throws -> RoomAnalysis {
    let file = try room(name)
    return analyzeRoom(file.room, kind: file.kind)
}

/// The names (without `.json`) of the files of a fixtures folder, sorted.
private func fixtureNames(_ folder: String) throws -> [String] {
    guard let url = Bundle.module.url(forResource: "Fixtures/\(folder)", withExtension: nil) else {
        throw NSError(domain: "fixture", code: 2, userInfo: [NSLocalizedDescriptionKey: "missing folder \(folder)"])
    }
    return try FileManager.default.contentsOfDirectory(atPath: url.path)
        .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
}

private func axisAligned(_ a: RoomAnalysis) -> Bool {
    a.walls.allSatisfy { min(abs($0.a.x - $0.b.x), abs($0.a.y - $0.b.y)) < 0.01 }
}

final class RoomAnalyzerTests: XCTestCase {
    // MARK: Golden: the Swift analysis against what HomeSku's TypeScript gives

    /// Compares field by field and names the fixture and the path of each difference.
    private struct Comparison {
        let fixture: String
        var failures: [String] = []

        mutating func num(_ path: String, _ got: Double, _ want: Double) {
            if got == want { return }
            if !(abs(got - want) <= 1e-7) { failures.append("\(path): got \(got), expected \(want)") }
        }

        mutating func eq<T: Equatable>(_ path: String, _ got: T, _ want: T) {
            if got != want { failures.append("\(path): got \(got), expected \(want)") }
        }

        mutating func pt(_ path: String, _ got: Pt, _ want: Pt) {
            num("\(path).x", got.x, want.x)
            num("\(path).y", got.y, want.y)
        }

        /// Compares two lists; returns false (and records it) when their lengths differ.
        mutating func list<T>(_ path: String, _ got: [T], _ want: [T], each: (inout Comparison, String, T, T) -> Void) {
            if got.count != want.count {
                failures.append("\(path): \(got.count) items, expected \(want.count)")
                return
            }
            for (i, pair) in zip(got, want).enumerated() { each(&self, "\(path)[\(i)]", pair.0, pair.1) }
        }

        mutating func points(_ path: String, _ got: [Pt], _ want: [Pt]) {
            list(path, got, want) { $0.pt($1, $2, $3) }
        }

        mutating func compare(_ got: RoomAnalysis, _ want: RoomAnalysis) {
            eq("empty", got.empty, want.empty)
            eq("kind", got.kind, want.kind)
            num("angle", got.angle, want.angle)
            points("outline", got.outline, want.outline)
            eq("closed", got.closed, want.closed)
            list("walls", got.walls, want.walls) { c, p, g, w in
                c.eq("\(p).id", g.id, w.id)
                c.eq("\(p).letter", g.letter, w.letter)
                c.pt("\(p).a", g.a, w.a)
                c.pt("\(p).b", g.b, w.b)
                c.num("\(p).length", g.length, w.length)
                c.num("\(p).height", g.height, w.height)
            }
            list("openings", got.openings, want.openings) { c, p, g, w in
                c.eq("\(p).id", g.id, w.id)
                c.eq("\(p).kind", g.kind, w.kind)
                c.pt("\(p).a", g.a, w.a)
                c.pt("\(p).b", g.b, w.b)
                c.num("\(p).width", g.width, w.width)
                c.num("\(p).height", g.height, w.height)
                c.num("\(p).sill", g.sill, w.sill)
                c.eq("\(p).wall", g.wall, w.wall)
            }
            list("objects", got.objects, want.objects) { c, p, g, w in
                c.eq("\(p).id", g.id, w.id)
                c.eq("\(p).category", g.category, w.category)
                c.points("\(p).corners", g.corners, w.corners)
                c.pt("\(p).center", g.center, w.center)
                c.num("\(p).width", g.width, w.width)
                c.num("\(p).depth", g.depth, w.depth)
                c.num("\(p).height", g.height, w.height)
                c.num("\(p).base", g.base, w.base)
                c.num("\(p).footprint", g.footprint, w.footprint)
                c.eq("\(p).floorStanding", g.floorStanding, w.floorStanding)
                c.eq("\(p).placement", g.placement, w.placement)
                c.eq("\(p).wall", g.wall, w.wall)
            }
            list("inventory", got.inventory, want.inventory) { c, p, g, w in
                c.eq("\(p).category", g.category, w.category)
                c.eq("\(p).count", g.count, w.count)
            }
            num("floorArea", got.floorArea, want.floorArea)
            num("perimeter", got.perimeter, want.perimeter)
            num("ceilingHeight", got.ceilingHeight, want.ceilingHeight)
            num("volume", got.volume, want.volume)
            num("length", got.length, want.length)
            num("width", got.width, want.width)
            eq("shape", got.shape, want.shape)
            eq("corners", got.corners, want.corners)
            num("furnitureArea", got.furnitureArea, want.furnitureArea)
            num("occupancy", got.occupancy, want.occupancy)
            num("freeArea", got.freeArea, want.freeArea)
            num("bounds.minX", got.bounds.minX, want.bounds.minX)
            num("bounds.minY", got.bounds.minY, want.bounds.minY)
            num("bounds.maxX", got.bounds.maxX, want.bounds.maxX)
            num("bounds.maxY", got.bounds.maxY, want.bounds.maxY)
            list("warnings", got.warnings, want.warnings) { c, p, g, w in
                c.eq("\(p).code", g.code, w.code)
                c.eq("\(p).count", g.count, w.count)
            }
        }
    }

    func testEveryRoomFixtureMatchesTheTypeScriptAnalysis() throws {
        let rooms = try fixtureNames("rooms")
        XCTAssertGreaterThanOrEqual(rooms.count, 20, "the fixtures are missing")
        XCTAssertEqual(rooms, try fixtureNames("analysis"), "every room needs its expected analysis, and the other way round")
        for name in rooms {
            let file = try room(name)
            let expected = try JSONDecoder().decode(RoomAnalysis.self, from: fixture("analysis/\(name).json"))
            var comparison = Comparison(fixture: name)
            comparison.compare(analyzeRoom(file.room, kind: file.kind), expected)
            for failure in comparison.failures {
                XCTFail("\(name): \(failure)")
            }
        }
    }

    // MARK: Ported from analyze.test.ts

    func testRectangularRoomAreaDimensionsCeilingAndVolume() throws {
        let a = try analysis("demo-living-room")
        XCTAssertTrue(a.closed)
        XCTAssertEqual(a.shape, .rectangular)
        XCTAssertEqual(a.corners, 4)
        XCTAssertEqual(a.floorArea, 5.2 * 3.8, accuracy: 0.05)
        XCTAssertEqual(a.length, 5.2, accuracy: 0.05)
        XCTAssertEqual(a.width, 3.8, accuracy: 0.05)
        XCTAssertEqual(a.perimeter, 2 * (5.2 + 3.8), accuracy: 0.1)
        XCTAssertEqual(a.ceilingHeight, 2.5, accuracy: 0.001)
        XCTAssertEqual(a.volume, 5.2 * 3.8 * 2.5, accuracy: 0.2)
        XCTAssertEqual(a.warnings, [])
    }

    func testTheResultDoesNotDependOnHowTheRoomIsRotatedInTheWorld() throws {
        let base = try analysis("case-living-rot-0")
        for rotation in ["90", "137", "211", "neg75"] {
            let a = try analysis("case-living-rot-\(rotation)")
            XCTAssertEqual(a.floorArea, base.floorArea, accuracy: 0.02, "area at \(rotation)°")
            XCTAssertEqual(a.length, base.length, accuracy: 0.02, "length at \(rotation)°")
            XCTAssertEqual(a.shape, .rectangular)
            // The plan always shows the long side horizontally.
            XCTAssertGreaterThanOrEqual(a.bounds.maxX - a.bounds.minX, a.bounds.maxY - a.bounds.minY - 0.01)
        }
    }

    func testWallsAreLetteredFromTheTopWallClockwise() throws {
        let a = try analysis("demo-living-room")
        XCTAssertEqual(a.walls.map(\.letter), ["A", "B", "C", "D"])
        let top = a.walls[0]
        XCTAssertEqual(top.a.y, top.b.y, accuracy: 0.05, "wall A is horizontal")
        let others = a.walls.dropFirst().map { ($0.a.y + $0.b.y) / 2 }
        XCTAssertTrue(others.allSatisfy { $0 >= (top.a.y + top.b.y) / 2 - 0.05 }, "wall A is the topmost")
        XCTAssertEqual(a.walls[0].length, 5.2, accuracy: 0.05)
        XCTAssertEqual(a.walls[1].length, 3.8, accuracy: 0.05)
    }

    func testLShapedRoom() throws {
        let a = try analysis("demo-studio")
        XCTAssertTrue(a.closed)
        XCTAssertEqual(a.shape, .lShaped)
        XCTAssertEqual(a.corners, 6)
        XCTAssertEqual(a.floorArea, 6 * 2.6 + 3.4 * 2.0, accuracy: 0.1)
        XCTAssertEqual(a.length, 6, accuracy: 0.05)
        XCTAssertEqual(a.width, 4.6, accuracy: 0.05)
        XCTAssertEqual(a.ceilingHeight, 2.6, accuracy: 0.001)
    }

    func testASquareRoomIsRecognised() throws {
        XCTAssertEqual(try analysis("case-square").shape, .square)
    }

    func testAWallSplitInTwoIsStillOneWall() throws {
        let a = try analysis("case-split-wall")
        XCTAssertEqual(a.corners, 4)
        XCTAssertEqual(a.walls.count, 4)
        XCTAssertEqual(a.floorArea, 5.2 * 3.8, accuracy: 0.05)
    }

    func testDoorsAndWindowsAreAttachedToTheRightWall() throws {
        let a = try analysis("demo-living-room")
        let doors = a.openings.filter { $0.kind == .door }
        let windows = a.openings.filter { $0.kind == .window }
        XCTAssertEqual(doors.count, 1)
        XCTAssertEqual(windows.count, 3)
        // The plan's frame is arbitrary (a 180° turn is possible): compare relations between walls.
        XCTAssertTrue(a.openings.allSatisfy { $0.wall != nil })
        XCTAssertEqual(windows[0].wall, windows[1].wall)
        XCTAssertNotEqual(windows[0].wall, windows[2].wall)
        XCTAssertNotEqual(doors[0].wall, windows[0].wall)
        XCTAssertNotEqual(doors[0].wall, windows[2].wall)
        func wall(_ letter: String?) -> PlanWall { a.walls.first { $0.letter == letter }! }
        XCTAssertEqual(wall(doors[0].wall).length, 3.8, accuracy: 0.05, "door wall length")
        XCTAssertEqual(wall(windows[0].wall).length, 5.2, accuracy: 0.05, "window wall length")
        XCTAssertEqual(doors[0].width, 0.9, accuracy: 1e-6)
        XCTAssertEqual(doors[0].sill, 0, accuracy: 0.01)
        XCTAssertEqual(windows[0].sill, 0.9, accuracy: 0.01)
    }

    func testFurnitureInventoryPlacementAndFloorCoverage() throws {
        let a = try analysis("demo-living-room")
        XCTAssertEqual(a.inventory[0], InventoryLine(category: "chair", count: 4))
        func byCategory(_ c: String) -> [PlanObject] { a.objects.filter { $0.category == c } }

        let door = a.openings.first { $0.kind == .door }!
        let sofa = byCategory("sofa")[0]
        XCTAssertEqual(sofa.placement, .againstWall)
        XCTAssertEqual(a.walls.first { $0.letter == sofa.wall }!.length, 5.2, accuracy: 0.05, "sofa wall length")

        // The storage unit runs along the same wall as the door.
        let storage = byCategory("storage")[0]
        XCTAssertEqual(storage.placement, .againstWall)
        XCTAssertEqual(storage.wall, door.wall)

        XCTAssertEqual(byCategory("table")[0].placement, .central)

        // A wall-mounted television takes no floor.
        let tv = byCategory("television")[0]
        XCTAssertFalse(tv.floorStanding)
        XCTAssertEqual(a.openings.filter { $0.kind == .window && $0.wall == tv.wall }.count, 1)

        let floorStanding = a.objects.filter(\.floorStanding).reduce(0) { $0 + $1.footprint }
        XCTAssertEqual(a.furnitureArea, floorStanding, accuracy: 1e-9)
        XCTAssertEqual(a.occupancy, floorStanding / a.floorArea, accuracy: 1e-9)
        XCTAssertEqual(a.freeArea, a.floorArea - floorStanding, accuracy: 1e-9)
    }

    func testARoomMissingOneWallIsClosedAcrossTheGapForItsFloorAndWarns() throws {
        let a = try analysis("case-missing-wall")
        XCTAssertFalse(a.closed)
        XCTAssertEqual(a.shape, .unknown)
        XCTAssertGreaterThan(a.floorArea, 0)
        XCTAssertTrue(a.warnings.contains { $0.code == .openLoop })
    }

    func testACorridorOpenAtOneEndHasTheFloorOfItsWallsNotTheirConvexHull() throws {
        for rotation in ["0", "42", "107", "neg30"] {
            let a = try analysis("case-corridor-open-\(rotation)")
            XCTAssertFalse(a.closed, rotation)
            XCTAssertTrue(a.warnings.contains { $0.code == .openLoop })
            // The area of the T (4.8 × 1.2 + 1 × 2.2 + 1.2 × 1), not the much larger hull's.
            XCTAssertEqual(a.floorArea, 4.8 * 1.2 + 1 * 2.2 + 1.2 * 1, accuracy: 0.08, "area at \(rotation)°")
            XCTAssertTrue(axisAligned(a), "walls along the axes at \(rotation)°")
        }
    }

    func testTheOpenEndOfACorridorIsSquaredOffAtTheLongerOfItsTwoWalls() throws {
        // The right wall of the end stops at 3.4 m, the left one goes to 3.9 m: the floor goes to 3.9 m.
        let a = try analysis("case-corridor-squared")
        XCTAssertEqual(a.floorArea, 4.8 * 1.2 + 1 * 2.7 + 1.2 * 1, accuracy: 0.08)
        XCTAssertTrue(axisAligned(a))
    }

    func testARoomOpenInTwoPlacesKeepsTheConvexHullButStillLiesAlongItsWalls() throws {
        let a = try analysis("case-corridor-open-twice")
        XCTAssertFalse(a.closed)
        XCTAssertTrue(axisAligned(a))
        XCTAssertGreaterThan(a.floorArea, 4.8 * 1.2 + 1 * 2.2 + 1.2 * 1 + 1)
    }

    func testNoWallsYieldsAnEmptyAnalysis() throws {
        let a = try analysis("case-no-walls")
        XCTAssertTrue(a.empty)
        XCTAssertEqual(a.floorArea, 0)
        XCTAssertEqual(a.warnings.count, 1)
        XCTAssertEqual(a.warnings.first?.code, .noWalls)
    }

    func testEveryDemoRoomHasAClosedOutlineIndoorsAndAnOpenOneOutdoors() throws {
        for name in ["demo-living-room", "demo-studio", "demo-hall", "demo-terrace"] {
            let file = try room(name)
            let a = analyzeRoom(file.room, kind: file.kind)
            XCTAssertEqual(a.closed, file.kind == .indoor, name)
        }
    }

    func testAnOpenTerraceIsAnalysedWithoutCeilingVolumeOrClosedLoopWarnings() throws {
        let file = try room("demo-terrace")
        let a = analyzeRoom(file.room, kind: .outdoor)
        XCTAssertFalse(a.empty)
        XCTAssertEqual(a.kind, .outdoor)
        XCTAssertFalse(a.closed)
        XCTAssertEqual(a.walls.count, 1)
        XCTAssertEqual(a.ceilingHeight, 0)
        XCTAssertEqual(a.volume, 0)
        XCTAssertEqual(a.warnings, [])
        // The objects stick out of the facade: the hull of the wall ends alone would not hold them.
        XCTAssertGreaterThan(a.floorArea, 0)
        XCTAssertEqual(a.objects.count, file.room.objects.count)
    }

    func testTheSameTerraceReadAsARoomWarnsAboutTheMissingWalls() throws {
        let a = try analysis("case-terrace-as-indoor")
        XCTAssertEqual(a.kind, .indoor)
        XCTAssertFalse(a.warnings.isEmpty)
    }

    func testOutdoorsWithoutAnyWallTheAreaFollowsTheDetectedObjects() throws {
        let a = try analysis("case-outdoor-no-walls")
        XCTAssertFalse(a.empty)
        XCTAssertEqual(a.walls.count, 0)
        XCTAssertGreaterThan(a.floorArea, 4, "area \(a.floorArea)")
        XCTAssertEqual(a.warnings.count, 1)
        XCTAssertEqual(a.warnings[0].code, .groundOnly)

        // With neither wall nor object there is nothing to read, outdoors or indoors.
        XCTAssertTrue(try analysis("case-outdoor-no-walls-no-objects").empty)
        // And indoors, a room with no wall stays empty even with objects.
        XCTAssertTrue(try analysis("case-indoor-no-walls-objects").empty)
    }

    // MARK: Beyond the TypeScript tests

    func testAFloorThatIsNotAtTheUsualHeightGivesTheSameSills() throws {
        let file = try room("case-floor-y")
        let a = analyzeRoom(file.room)
        XCTAssertEqual(roomFloorY(file.room), 0.35, accuracy: 1e-9)
        let door = a.openings.first { $0.kind == .door }!
        XCTAssertEqual(door.sill, 0, accuracy: 0.01)
        XCTAssertEqual(a.openings.first { $0.kind == .window }!.sill, 0.8, accuracy: 0.01)
    }

    func testRoomFloorYIsTheMedianOfTheWallBottomsOrTheLowestObject() throws {
        let file = try room("demo-living-room")
        XCTAssertEqual(roomFloorY(file.room), -1.2, accuracy: 1e-9)
        var noWalls = file.room
        noWalls.walls = []
        XCTAssertEqual(roomFloorY(noWalls), -1.2, accuracy: 1e-9)
        noWalls.objects = []
        XCTAssertEqual(roomFloorY(noWalls), Double.infinity)
    }

    func testAFixedAngleKeepsThePlanOrientation() throws {
        let file = try room("demo-living-room")
        let free = analyzeRoom(file.room)
        let turned = analyzeRoom(file.room, angle: free.angle + Double.pi / 2)
        XCTAssertEqual(turned.angle, free.angle + Double.pi / 2)
        XCTAssertGreaterThan(turned.width, turned.length, "the long side now runs along y")
        XCTAssertEqual(turned.floorArea, free.floorArea, accuracy: 1e-9)
        XCTAssertEqual(analyzeRoom(file.room, angle: 0).angle, 0, "an angle of 0 is a fixed angle, not a missing one")
    }

    func testAJointKeepsASplitWallAsTwoWalls() throws {
        let file = try room("case-split-wall")
        let free = analyzeRoom(file.room)
        // The world point where the two halves of the first wall meet.
        let halves = file.room.walls.prefix(2).map(surfaceSegment)
        let joint = mid(halves[0].center, halves[1].center)
        let a = analyzeRoom(file.room, joints: [joint])
        XCTAssertEqual(a.walls.count, free.walls.count + 1)
        XCTAssertEqual(a.corners, free.corners, "a joint is not a corner")
        XCTAssertEqual(a.shape, .rectangular)
    }

    func testTheInventoryIsSortedByCountThenName() throws {
        let a = try analysis("demo-living-room")
        XCTAssertEqual(a.inventory.map(\.category), ["chair", "sofa", "storage", "table", "television"])
    }

    func testTagsDoNotChangeTheAnalysis() throws {
        let file = try room("case-tags")
        XCTAssertEqual(file.room.tags?.count, 3)
        var bare = file.room
        bare.tags = nil
        XCTAssertEqual(analyzeRoom(file.room), analyzeRoom(bare))
    }
}
