import Foundation
import XCTest
@testable import HomeSkanKit

/// Reads a fixture of `Fixtures/` (written by tools/golden from HomeSku's own code).
func fixture(_ path: String) throws -> Data {
    guard let url = Bundle.module.url(forResource: "Fixtures/\(path)", withExtension: nil) else {
        throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "missing fixture \(path)"])
    }
    return try Data(contentsOf: url)
}

/// A room fixture: `{ kind, room }`.
struct RoomFixture: Decodable {
    let kind: SceneKind
    let room: RoomData
}

final class RoomDataTests: XCTestCase {
    func testReadsTheDemoRooms() throws {
        for name in ["demo-living-room", "demo-studio", "demo-hall", "demo-terrace"] {
            let file = try JSONDecoder().decode(RoomFixture.self, from: fixture("rooms/\(name).json"))
            XCTAssertFalse(file.room.walls.isEmpty, name)
        }
    }

    func testAWrappedRoomOpens() throws {
        let json = #"{"room":{"walls":[],"objects":[{"id":"o","category":"sofa","dimensions":[2,0.8,0.9],"transform":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1]}]}}"#
        let room = try JSONDecoder().decode(RoomData.self, from: Data(json.utf8))
        XCTAssertEqual(room.objects.first?.category, "sofa")
    }

    func testSomethingThatIsNotARoomIsRefused() {
        XCTAssertThrowsError(try JSONDecoder().decode(RoomData.self, from: Data(#"{"name":"x"}"#.utf8)))
    }

    func testABrokenTagIsLeftOutAndTheRoomStays() throws {
        let json = #"{"walls":[],"tags":[{"id":"t1","type":"plant","at":[0,0,0],"look":[1,0]},{"id":"bad id!","type":"plant","at":[0,0,0],"look":[1,0]},{"id":"t2"}]}"#
        let room = try JSONDecoder().decode(RoomData.self, from: Data(json.utf8))
        XCTAssertEqual(room.tags?.map(\.id), ["t1"])
    }

    func testRoundTripKeepsTheJSONShape() throws {
        let room = RoomData(
            walls: [Surface(id: "w", dimensions: [3, 2.5, 0], transform: Array(repeating: 0, count: 16))],
            doors: [Surface(id: "d", dimensions: [0.9, 2, 0], transform: Array(repeating: 0, count: 16), isOpen: true)])
        let data = try JSONEncoder().encode(room)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertNil(object?["tags"], "no tags key when there is none")
        XCTAssertEqual(((object?["doors"] as? [[String: Any]])?.first?["isOpen"]) as? Bool, true)
        XCTAssertEqual(try JSONDecoder().decode(RoomData.self, from: data), room)
    }
}
