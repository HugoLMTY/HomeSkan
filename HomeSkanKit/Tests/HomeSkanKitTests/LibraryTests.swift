import Foundation
import XCTest
@testable import HomeSkanKit

final class LibraryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func demoRoom() throws -> RoomData {
        try JSONDecoder().decode(RoomFixture.self, from: fixture("rooms/demo-living-room.json")).room
    }

    private func scan(_ id: String, at time: String, group: String? = nil) throws -> RoomScan {
        RoomScan(id: id, name: "Room \(id)", capturedAt: time, kind: .indoor, room: try demoRoom(), groupId: group)
    }

    /// A scan file exactly as HomeSku's Capacitor app wrote it (`libraryFileOf`), with a draft and a position.
    func testReadsAFileWrittenByHomeSkusApp() throws {
        let room = String(decoding: try JSONEncoder().encode(try demoRoom()), as: UTF8.self)
        let json = """
        {"id":"slz8k2abc123","name":"  Salon  ","capturedAt":"2026-12-19T18:02:11.532Z","source":"import","kind":"indoor",\
        "room":\(room),"draft":{"id":"6F1C2A54-0B7E-4C33-9D2A-8E1B3A7F0C11","segments":2,"resumable":true},\
        "geo":{"lat":48.8566,"lon":2.3522,"accuracy":12.5,"bearing":-30},"groupId":"slz8k1grp000","delivery":"sent"}
        """
        let scan = try JSONDecoder().decode(RoomScan.self, from: Data(json.utf8))
        XCTAssertEqual(scan.name, "Salon")
        XCTAssertEqual(scan.source, "roomplan")
        XCTAssertEqual(scan.draft, ScanDraft(id: "6F1C2A54-0B7E-4C33-9D2A-8E1B3A7F0C11", segments: 2, resumable: true))
        XCTAssertEqual(scan.geo?.bearing, 330)
        XCTAssertEqual(scan.groupId, "slz8k1grp000")
        XCTAssertEqual(scan.delivery, .sent)
        XCTAssertEqual(scan.room.walls.count, 4)
    }

    func testOddFieldsAreDroppedButTheScanStays() throws {
        let room = String(decoding: try JSONEncoder().encode(try demoRoom()), as: UTF8.self)
        let json = """
        {"id":"s1","name":"","capturedAt":"2026-12-19T18:02:11Z","kind":"garden","room":\(room),\
        "draft":{"segments":2},"geo":{"lat":120,"lon":2,"accuracy":3},"groupId":"../etc","delivery":"maybe"}
        """
        let scan = try JSONDecoder().decode(RoomScan.self, from: Data(json.utf8))
        XCTAssertEqual(scan.name, "Scan")
        XCTAssertEqual(scan.kind, .indoor)
        XCTAssertNil(scan.draft)
        XCTAssertNil(scan.geo)
        XCTAssertNil(scan.groupId)
        XCTAssertNil(scan.delivery)
    }

    func testAScanWithABadIdDateOrRoomDoesNotRead() throws {
        let room = String(decoding: try JSONEncoder().encode(try demoRoom()), as: UTF8.self)
        for json in [
            #"{"id":"../x","name":"a","capturedAt":"2026-12-19T18:02:11Z","room":\#(room)}"#,
            #"{"id":"s1","name":"a","capturedAt":"yesterday","room":\#(room)}"#,
            #"{"id":"s1","name":"a","capturedAt":"2026-12-19T18:02:11Z","room":{"name":"x"}}"#,
        ] {
            XCTAssertThrowsError(try JSONDecoder().decode(RoomScan.self, from: Data(json.utf8)))
        }
    }

    func testTheStoreWritesReadsAndCountsWhatDoesNotRead() throws {
        let store = LibraryStore(folder: folder)
        try store.save(try scan("s1", at: "2026-12-19T10:00:00.000Z"))
        try store.save(try scan("s2", at: "2026-12-20T10:00:00.000Z"))
        try Data("{broken".utf8).write(to: folder.appendingPathComponent("Scans/s3.json"))
        let read = store.read()
        XCTAssertEqual(read.library.scans.map(\.id), ["s2", "s1"], "most recent first")
        XCTAssertEqual(read.unreadable, 1)
        XCTAssertNotNil(read.reason)

        try store.delete("s1")
        XCTAssertEqual(store.read().library.scans.map(\.id), ["s2"])
        XCTAssertThrowsError(try store.delete("../s2"))
    }

    func testGroupsAreKeptAndBadOnesDropped() throws {
        let store = LibraryStore(folder: folder)
        try store.saveGroups([ScanGroup(id: "g1", name: "Maison", createdAt: "2026-12-20T10:00:00.000Z")])
        XCTAssertEqual(store.read().library.groups.map(\.name), ["Maison"])

        let raw = #"[{"id":"g1","name":" A ","createdAt":"x"},{"id":"g1","name":"dup"},{"id":"../g","name":"b"},{"id":"g2","name":"  "},{"id":"g3","name":"C"}]"#
        let groups = Library.parseGroups(Data(raw.utf8))
        XCTAssertEqual(groups.map(\.id), ["g1", "g3"])
        XCTAssertEqual(groups.first?.name, "A")
        XCTAssertEqual(groups.first?.createdAt, "1970-01-01T00:00:00.000Z")
    }

    func testGroupsHoldTheirScansAndAScanOfADeletedGroupIsLoose() throws {
        var library = Library(
            scans: [try scan("s1", at: "2026-12-19T10:00:00.000Z", group: "g1"), try scan("s2", at: "2026-12-20T10:00:00.000Z")],
            groups: [ScanGroup(id: "g1", name: "Maison", createdAt: "2026-12-20T10:00:00.000Z")])
        XCTAssertEqual(library.scans(in: "g1").map(\.id), ["s1"])
        XCTAssertEqual(library.scans(in: nil).map(\.id), ["s2"])
        library.setGroups([])
        XCTAssertEqual(library.scans(in: nil).map(\.id), ["s2", "s1"])
    }

    func testMovingRenamingAndGroupRules() throws {
        let library = Library(
            scans: [try scan("s1", at: "2026-12-19T10:00:00.000Z")],
            groups: [ScanGroup(id: "g1", name: "Maison", createdAt: "2026-12-20T10:00:00.000Z")])
        let s1 = library.scan("s1")!
        XCTAssertEqual(library.moved(s1, to: "g1")?.groupId, "g1")
        XCTAssertNil(library.moved(s1, to: "nope"), "no such group")
        XCTAssertNil(library.moved(s1, to: nil), "already in no group")
        XCTAssertEqual(Library.renamed(s1, to: "  Cuisine ")?.name, "Cuisine")
        XCTAssertNil(Library.renamed(s1, to: "   "))
        XCTAssertEqual(Library.renamed(s1, to: String(repeating: "a", count: 300))?.name.count, 120)
        XCTAssertNil(library.addingGroup(named: " ", id: "g2", createdAt: Library.timestamp()))
        XCTAssertEqual(library.addingGroup(named: "Jardin", id: "g2", createdAt: Library.timestamp())?.map(\.name), ["Maison", "Jardin"])
        XCTAssertEqual(library.renamingGroup("g1", to: "Appart")?.first?.name, "Appart")
        XCTAssertNil(library.renamingGroup("nope", to: "x"))
    }

    func testAScanFromTheScreenPausedThenResumedThenKeptAsIs() throws {
        let library = Library(groups: [ScanGroup(id: "g1", name: "Maison", createdAt: "2026-12-20T10:00:00.000Z")])
        let paused = ScanReport(room: try demoRoom(), status: .paused, draftId: "D1", resumable: true, segments: 2)
        let scan = library.newScan(from: paused, id: "s1", name: "Pièce 1", kind: .indoor, groupId: "g1", capturedAt: Library.timestamp())
        XCTAssertEqual(scan.draft, ScanDraft(id: "D1", segments: 2, resumable: true))
        XCTAssertEqual(scan.groupId, "g1")
        XCTAssertNil(library.newScan(from: paused, id: "s2", name: "x", kind: .indoor, groupId: "gone", capturedAt: Library.timestamp()).groupId)

        let finished = Library.resumed(scan, with: ScanReport(room: try demoRoom(), status: .complete, mapId: "M1", resumable: true, segments: 3))
        XCTAssertNil(finished.draft)
        XCTAssertEqual(finished.mapId, "M1")
        XCTAssertNil(Library.keptAsIs(scan).draft)
    }

    func testNamesIdsAndDates() throws {
        XCTAssertEqual(Library.nextName([], { "Pièce \($0)" }), "Pièce 1")
        let taken = [try scan("s1", at: "2026-12-19T10:00:00.000Z")].map { s -> RoomScan in var s = s; s.name = "pièce 2"; return s }
        XCTAssertEqual(Library.nextName(taken, { "Pièce \($0)" }), "Pièce 3")
        let id = Library.newId()
        XCTAssertTrue(Library.isLibraryId(id))
        XCTAssertTrue(id.hasPrefix("s"))
        XCTAssertTrue(Library.isDate(Library.timestamp()))
        XCTAssertTrue(Library.timestamp(Date(timeIntervalSince1970: 0)).hasPrefix("1970-01-01T00:00:00.000"))
    }

    func testTheSummaryGivesTheAreaIndoorsAndOutdoors() throws {
        var s = try scan("s1", at: "2026-12-19T10:00:00.000Z")
        XCTAssertEqual(ScanSummary(s).area, 19.8)
        XCTAssertEqual(ScanSummary(s).walls, 4)
        let terrace = try JSONDecoder().decode(RoomFixture.self, from: fixture("rooms/demo-terrace.json"))
        s.kind = terrace.kind
        s.room = terrace.room
        XCTAssertEqual(ScanSummary(s).area, (analyzeRoom(terrace.room, kind: .outdoor).floorArea * 10).rounded() / 10)
        XCTAssertNotNil(ScanSummary(s).area)
        s.room = RoomData()
        XCTAssertNil(ScanSummary(s).area, "nothing to read, no area")
    }
}
