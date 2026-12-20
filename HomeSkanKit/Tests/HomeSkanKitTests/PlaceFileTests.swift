import Foundation
import XCTest
@testable import HomeSkanKit

/// The place-file export against the files HomeSku's own code writes (tools/golden/place.ts).
final class PlaceFileTests: XCTestCase {
    private struct PlaceInput: Decodable {
        var name: String
        var scans: [RoomScan]
    }

    private static let exportedAt = "2026-03-01T12:00:00.000Z"

    /// The path of the first difference between two JSON values (numbers within 1e-9, everything else exact), or nil.
    private func firstDifference(_ got: Any, _ want: Any, _ path: String = "$") -> String? {
        if let g = got as? [String: Any], let w = want as? [String: Any] {
            for key in Set(g.keys).union(w.keys).sorted() {
                guard let gv = g[key] else { return "\(path).\(key): missing, expected \(w[key]!)" }
                guard let wv = w[key] else { return "\(path).\(key): unexpected \(gv)" }
                if let d = firstDifference(gv, wv, "\(path).\(key)") { return d }
            }
            return nil
        }
        if let g = got as? [Any], let w = want as? [Any] {
            if g.count != w.count { return "\(path): \(g.count) items, expected \(w.count)" }
            for (i, pair) in zip(g, w).enumerated() {
                if let d = firstDifference(pair.0, pair.1, "\(path)[\(i)]") { return d }
            }
            return nil
        }
        if let g = got as? NSNumber, let w = want as? NSNumber {
            // Booleans are NSNumbers too: they must stay booleans.
            let gBool = isJSONBool(g), wBool = isJSONBool(w)
            if gBool != wBool { return "\(path): got \(g), expected \(w)" }
            return abs(g.doubleValue - w.doubleValue) <= 1e-9 ? nil : "\(path): got \(g), expected \(w)"
        }
        if got is NSNull && want is NSNull { return nil }
        if let g = got as? String, let w = want as? String { return g == w ? nil : "\(path): got \"\(g)\", expected \"\(w)\"" }
        return "\(path): got \(got), expected \(want)"
    }

    private func isJSONBool(_ n: NSNumber) -> Bool {
        // Both encoders write JSON `true`/`false`, which JSONSerialization reads as the shared boolean singletons.
        n === (true as NSNumber) || n === (false as NSNumber)
    }

    private func check(_ name: String) throws {
        let input = try JSONDecoder().decode(PlaceInput.self, from: fixture("place/\(name).input.json"))
        let data = try placeFileData(name: input.name, scans: input.scans, exportedAt: Self.exportedAt)
        let got = try JSONSerialization.jsonObject(with: data)
        let want = try JSONSerialization.jsonObject(with: fixture("place/\(name).expected.json"))
        if let difference = firstDifference(got, want) { XCTFail("\(name): \(difference)") }
    }

    func testFourDemoRooms() throws { try check("demo-rooms") }
    func testTags() throws { try check("tags") }
    func testStairs() throws { try check("stairs") }
    func testSingleScan() throws { try check("single") }

    func testDroppedFieldsAreAbsent() throws {
        let input = try JSONDecoder().decode(PlaceInput.self, from: fixture("place/demo-rooms.input.json"))
        XCTAssertNotNil(input.scans[1].mapId)
        XCTAssertNotNil(input.scans[1].groupId)
        let data = try placeFileData(name: input.name, scans: input.scans, exportedAt: Self.exportedAt)
        let text = String(decoding: data, as: UTF8.self)
        for key in ["mapId", "draft", "delivery", "groupId"] { XCTAssertFalse(text.contains("\"\(key)\""), key) }
        XCTAssertTrue(text.contains("\"geo\""))
    }

    func testPlaceFileNameDropsAccents() {
        XCTAssertEqual(placeFileName("Salon d'été"), "salon-d-ete.homesku.json")
        XCTAssertEqual(placeFileName(""), "place.homesku.json")
    }

    func testUnknownTagTypeGivesNoProp() throws {
        let tags = [
            ScanTag(id: "t1", type: "teleporter", at: [0, 0, 0], look: [1, 0]),
            ScanTag(id: "t2", type: "plant", at: [1, 0, 1], look: [0, 1]),
        ]
        let scan = RoomScan(id: "s1", name: "R", capturedAt: "2026-01-01T00:00:00.000Z", kind: .indoor, room: RoomData(tags: tags))
        let data = try placeFileData(name: "P", scans: [scan], exportedAt: Self.exportedAt)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let places = try XCTUnwrap(root["places"] as? [[String: Any]])
        let scans = try XCTUnwrap(places[0]["scans"] as? [[String: Any]])
        let props = try XCTUnwrap(scans[0]["props"] as? [[String: Any]])
        XCTAssertEqual(props.map { $0["id"] as? String }, ["tag-t2"])
    }

    func testEmptyListGivesAValidFile() throws {
        let data = try placeFileData(name: "Empty", scans: [], exportedAt: Self.exportedAt)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(root["format"] as? String, "seedar-place")
        XCTAssertEqual(root["version"] as? Int, 1)
        let places = try XCTUnwrap(root["places"] as? [[String: Any]])
        XCTAssertEqual(places.count, 1)
        XCTAssertEqual(places[0]["createdAt"] as? String, Self.exportedAt)
        XCTAssertEqual((places[0]["scans"] as? [Any])?.count, 0)
        XCTAssertEqual((places[0]["floors"] as? [Any])?.count, 0)
    }
}
