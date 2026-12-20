import Foundation
import XCTest
@testable import HomeSkanKit

/// The whole chain in Swift (room JSON, then the reading of the room, then the STL files) gives the same bytes as HomeSku's
/// own export of the same rooms. The other tests check each step against HomeSku separately.
final class EndToEndTests: XCTestCase {
    func testSwiftReadingAndExportGiveHomeSkusFiles() throws {
        for name in ["demo-living-room", "demo-studio", "demo-hall", "demo-terrace"] {
            let file = try JSONDecoder().decode(RoomFixture.self, from: fixture("rooms/\(name).json"))
            let files = roomStlFiles(analyzeRoom(file.room, kind: file.kind))
            let order = try JSONDecoder().decode([String].self, from: fixture("stl/\(name)/order.json"))
            XCTAssertEqual(files.map(\.path), order, name)
            for exported in files {
                let expected = try fixture("stl/\(name)/files/\(exported.path)")
                XCTAssertTrue(exported.data == expected, "\(name): \(exported.path) differs from HomeSku's")
            }
        }
    }
}
