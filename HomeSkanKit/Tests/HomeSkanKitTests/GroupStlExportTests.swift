import Foundation
import XCTest
@testable import HomeSkanKit

final class GroupStlExportTests: XCTestCase {
    private func file(_ files: [ExportFile], _ path: String) -> ExportFile? { files.first { $0.path == path } }

    private func group(_ names: [String]) throws -> (rooms: [(name: String, analysis: RoomAnalysis)], files: [ExportFile]) {
        let rooms = try names.map { (name: $0, analysis: try stlAnalysis($0)) }
        return (rooms, groupStlFiles(rooms))
    }

    private func emptied(_ analysis: RoomAnalysis) -> RoomAnalysis {
        var copy = analysis
        copy.empty = true
        return copy
    }

    func testRoomsAreSideBySideOneMetreApartAndDoNotOverlap() throws {
        let (_, files) = try group(["demo-living-room", "demo-studio", "demo-hall", "demo-terrace"])
        let boxes = (1...4).map { n -> Box in
            let path = files.map(\.path).first { $0.hasPrefix("rooms/\(n)-") && $0.hasSuffix("/room.stl") }!
            return box(parseStl(utf8(file(files, path)!.data)))
        }
        for k in 1..<boxes.count {
            XCTAssertNear(boxes[k].min.x - boxes[k - 1].max.x, 1000, 0.05, "gap before room \(k + 1)")
        }
        for b in boxes {
            XCTAssertNear((b.min.z + b.max.z) / 2, 0, 0.05, "Z centre")
            XCTAssertNear(b.min.y, -100, 0.01, "floor slab underside (floor top at Y = 0)")
        }
        // One centring for the whole group.
        XCTAssertNear((boxes[0].min.x + boxes[3].max.x) / 2, 0, 0.05, "centred in X")
        let all = box(parseStl(utf8(file(files, "group.stl")!.data)))
        XCTAssertNear(all.min.x, boxes[0].min.x, 0.01, "group.stl spans the rooms")
        XCTAssertNear(all.max.x, boxes[3].max.x, 0.01, "group.stl spans the rooms")
    }

    func testEachRoomFolderIsTheSingleRoomExportUpToATranslation() throws {
        let names = ["demo-studio", "demo-living-room", "demo-hall"]
        let (rooms, files) = try group(names)
        for (index, room) in rooms.enumerated() {
            let folder = "rooms/\(index + 1)-\(exportName(room.name))/"
            let single = roomStlFiles(room.analysis).filter { $0.path != "manifest.csv" }
            let inGroup = files.map(\.path).filter { $0.hasPrefix(folder) }
            XCTAssertEqual(inGroup.map { String($0.dropFirst(folder.count)) }, single.map(\.path), folder)

            // The translation is read on room.stl; every file must move by the same vector, and by nothing else.
            let a = box(parseStl(utf8(single[0].data)))
            let b = box(parseStl(utf8(file(files, folder + "room.stl")!.data)))
            let (dx, dy, dz) = (b.min.x - a.min.x, b.min.y - a.min.y, b.min.z - a.min.z)
            XCTAssertNear(dy, 0, 0.01, "no vertical move")
            for s in single {
                let expected = parseStl(utf8(s.data))
                let actual = parseStl(utf8(file(files, folder + s.path)!.data))
                XCTAssertEqual(actual.count, expected.count, s.path)
                for (t, u) in zip(actual, expected) {
                    for (p, q) in [(t.a, u.a), (t.b, u.b), (t.c, u.c)] {
                        XCTAssertNear(p.x - q.x, dx, 0.02, "\(folder)\(s.path) x")
                        XCTAssertNear(p.y - q.y, 0, 0.02, "\(folder)\(s.path) y")
                        XCTAssertNear(p.z - q.z, dz, 0.02, "\(folder)\(s.path) z")
                    }
                }
            }
        }
    }

    func testTheManifestHasOneRowPerFileMatchingItsBoundingBox() throws {
        let rooms = [
            (name: "Salon d’été", analysis: try stlAnalysis("demo-living-room")),
            (name: "He said \"hi\", ok", analysis: try stlAnalysis("demo-hall")),
        ]
        let files = groupStlFiles(rooms)
        let text = utf8(try XCTUnwrap(file(files, "manifest.csv")).data)
        let lines = text.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines[0], "file,room,group,category,min_x_mm,min_y_mm,min_z_mm,max_x_mm,max_y_mm,max_z_mm")
        XCTAssertEqual(lines.count - 1, files.count - 1)
        XCTAssertEqual(files.last?.path, "manifest.csv")
        XCTAssertEqual(files[0].path, "group.stl")

        XCTAssertTrue(lines[1].hasPrefix("group.stl,,all,,"), lines[1])
        XCTAssertTrue(lines.contains { $0.hasPrefix("rooms/1-salon-d-ete/walls.stl,Salon d’été,walls,,") })
        XCTAssertTrue(lines.contains { $0.hasPrefix("rooms/2-he-said-hi-ok/room.stl,\"He said \"\"hi\"\", ok\",all,,") })

        for (line, entry) in zip(lines.dropFirst(), files.dropLast()) {
            XCTAssertTrue(line.hasPrefix(entry.path + ","), line)
            let numbers = line.split(separator: ",", omittingEmptySubsequences: false).suffix(6).map { Double($0)! }
            let b = box(parseStl(utf8(entry.data)))
            for (m, v) in zip(numbers, [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z]) {
                XCTAssertNear(m, v, 0.1, "\(entry.path) box")
            }
        }
        let furniture = lines.first { $0.contains("/furniture/table-1.stl") }
        XCTAssertNotNil(furniture)
        XCTAssertTrue(furniture!.contains(",furniture,table,"))
    }

    func testGroupStlHoldsEveryRoom() throws {
        let (_, files) = try group(["demo-living-room", "demo-studio"])
        func facets(_ path: String) -> Int { utf8(file(files, path)!.data).components(separatedBy: "facet normal").count - 1 }
        let roomFiles = files.map(\.path).filter { $0.hasSuffix("/room.stl") }
        XCTAssertEqual(roomFiles.count, 2)
        XCTAssertEqual(facets("group.stl"), roomFiles.reduce(0) { $0 + facets($1) })
        // Every solid is still closed in the group frame (floor, ceiling and furniture files hold one solid each; the
        // wall files hold touching pieces whose shared faces are legitimately doubled).
        for path in files.map(\.path) where path.hasSuffix("/floor.stl") || path.hasSuffix("/ceiling.stl") || path.contains("/furniture/") {
            XCTAssertEqual(openEdges(parseStl(utf8(file(files, path)!.data))), 0, path)
        }
    }

    func testARoomWithoutSolidsIsSkippedButKeepsItsNumber() throws {
        let living = try stlAnalysis("demo-living-room")
        let studio = try stlAnalysis("demo-studio")
        let files = groupStlFiles([("Living", living), ("Nothing", emptied(living)), ("Studio", studio)])
        let paths = files.map(\.path)
        XCTAssertTrue(paths.contains("rooms/1-living/room.stl"))
        XCTAssertTrue(paths.contains("rooms/3-studio/room.stl"))
        XCTAssertFalse(paths.contains { $0.hasPrefix("rooms/2-") })

        // The skipped room takes no room on the line: the studio is 1 m after the living room.
        let first = box(parseStl(utf8(file(files, "rooms/1-living/room.stl")!.data)))
        let third = box(parseStl(utf8(file(files, "rooms/3-studio/room.stl")!.data)))
        XCTAssertNear(third.min.x - first.max.x, 1000, 0.05, "gap")
        XCTAssertFalse(utf8(file(files, "manifest.csv")!.data).contains("Nothing"))
    }

    func testNoRoomOrNoSolidGivesNoFile() throws {
        XCTAssertEqual(groupStlFiles([]), [])
        let living = try stlAnalysis("demo-living-room")
        XCTAssertEqual(groupStlFiles([("A", emptied(living)), ("B", emptied(living))]), [])
    }

    func testASingleRoomGroupIsTheRoomCentredLikeItsOwnExport() throws {
        let living = try stlAnalysis("demo-living-room")
        let files = groupStlFiles([("Living", living)])
        // Same frame as the room's own export; only rounding in the translation can differ, far below the printed precision.
        for s in roomStlFiles(living) where s.path != "manifest.csv" {
            let expected = parseStl(utf8(s.data))
            let actual = parseStl(utf8(try XCTUnwrap(file(files, "rooms/1-living/" + s.path)).data))
            XCTAssertEqual(actual.count, expected.count, s.path)
            for (t, u) in zip(actual, expected) {
                for (p, q) in [(t.a, u.a), (t.b, u.b), (t.c, u.c)] {
                    XCTAssertNear(p.x, q.x, 0.01, s.path)
                    XCTAssertNear(p.y, q.y, 0.01, s.path)
                    XCTAssertNear(p.z, q.z, 0.01, s.path)
                }
            }
        }
        XCTAssertEqual(
            utf8(try XCTUnwrap(file(files, "group.stl")).data).components(separatedBy: "facet normal").count,
            utf8(try XCTUnwrap(file(files, "rooms/1-living/room.stl")).data).components(separatedBy: "facet normal").count)
    }

    func testTheGroupExportZips() throws {
        let (_, files) = try group(["demo-living-room", "demo-hall"])
        XCTAssertGreaterThan(zipStore(files, date: Date(timeIntervalSince1970: 0)).count, files.reduce(0) { $0 + $1.data.count })
    }
}
