import ARKit
import Foundation
import RoomPlan

/// A scan set aside: the rooms already built and the place's ARKit map, so it can be resumed later.
@available(iOS 17.0, *)
struct RoomDraft {
    let id: String
    /// One room per scanned part, all in the same world frame.
    var rooms: [CapturedRoom]
    /// Without a map (ARKit could not produce one), relocalization is impossible: the scan can only be finished.
    var worldMap: ARWorldMap?
    /// The objects tagged by hand so far (`ScanTagger.swift`), in the same world frame.
    var tags: [ScanTag] = []
}

/// Scans on disk, one folder per scan: `rooms.json` (RoomPlan's `Codable`, while the scan is a draft), `tags.json` (the tagged objects,
/// likewise) and `world.map` (the place's ARKit map, to resume a draft or update a finished scan).
/// Application Support rather than Documents: this is working data that the user never opens.
@available(iOS 17.0, *)
enum RoomDraftStore {
    enum StoreError: Error {
        case invalidId
        case notFound
    }

    /// The identifier becomes a folder name: only UUIDs get through.
    private static func folder(for id: String) throws -> URL {
        guard UUID(uuidString: id) != nil else { throw StoreError.invalidId }
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return base.appendingPathComponent("Drafts", isDirectory: true).appendingPathComponent(id, isDirectory: true)
    }

    static func save(_ draft: RoomDraft) throws {
        var folder = try prepareFolder(for: draft.id)
        try JSONEncoder().encode(draft.rooms).write(to: folder.appendingPathComponent("rooms.json"), options: .atomic)
        try ScanTagFile.encode(draft.tags).write(to: folder.appendingPathComponent("tags.json"), options: .atomic)

        if let map = draft.worldMap {
            try write(map, in: folder)
        } else {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("world.map"))
        }
        try excludeFromBackup(&folder)
    }

    /// A finished scan keeps only the place's map: its parts are no longer needed, but it can still be updated.
    static func savePlace(id: String, map: ARWorldMap) throws {
        var folder = try prepareFolder(for: id)
        try write(map, in: folder)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("rooms.json"))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("tags.json"))
        try excludeFromBackup(&folder)
    }

    /// A scan resumed then finished without a new map keeps the old one, as long as there is one. False otherwise.
    static func keepPlace(id: String) -> Bool {
        guard let folder = try? folder(for: id),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent("world.map").path) else { return false }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("rooms.json"))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("tags.json"))
        return true
    }

    /// The parts of a place without a draft (finished scan) are absent: `rooms` is then empty.
    static func load(id: String) throws -> RoomDraft {
        let folder = try folder(for: id)
        let roomsData = try? Data(contentsOf: folder.appendingPathComponent("rooms.json"))
        let mapData = try? Data(contentsOf: folder.appendingPathComponent("world.map"))
        guard roomsData != nil || mapData != nil else { throw StoreError.notFound }

        let rooms = try roomsData.map { try JSONDecoder().decode([CapturedRoom].self, from: $0) } ?? []
        let map = mapData.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: $0) }
        let tags = ScanTagFile.decode(try? Data(contentsOf: folder.appendingPathComponent("tags.json")))
        return RoomDraft(id: id, rooms: rooms, worldMap: map, tags: tags)
    }

    private static func prepareFolder(for id: String) throws -> URL {
        let folder = try folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func write(_ map: ARWorldMap, in folder: URL) throws {
        let data = try NSKeyedArchiver.archivedData(withRootObject: map, requiringSecureCoding: true)
        try data.write(to: folder.appendingPathComponent("world.map"), options: .atomic)
    }

    /// A map can weigh tens of MB: no point backing it up to iCloud.
    private static func excludeFromBackup(_ folder: inout URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    static func delete(id: String) {
        guard let folder = try? folder(for: id) else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
