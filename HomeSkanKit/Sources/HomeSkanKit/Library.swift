import Foundation

// The scans kept on the iPhone and the groups they are sorted into. Same JSON as the library of HomeSku's
// Capacitor app (`src/lib/phone/library.ts` there), so files written by one read in the other.

/// A scan set aside before it was finished: its parts and the map of the place stay on the iPhone to resume it.
public struct ScanDraft: Codable, Equatable, Sendable {
    public var id: String
    public var segments: Int
    /// False when ARKit could not record the place: the scan can then only be kept as it is.
    public var resumable: Bool

    public init(id: String, segments: Int, resumable: Bool) {
        self.id = id
        self.segments = segments
        self.resumable = resumable
    }
}

/// Only scans HomeSku asked for carry this: `pending` until its server confirmed it, then `sent`.
public enum ScanDelivery: String, Codable, Sendable {
    case pending
    case sent
}

/// One scan of the library.
public struct RoomScan: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// ISO 8601 with milliseconds, like JavaScript's `toISOString()`: it sorts as text.
    public var capturedAt: String
    /// Always `roomplan` on the iPhone (HomeSku also has imported, demo and drawn rooms).
    public var source: String
    public var kind: SceneKind
    public var room: RoomData
    public var draft: ScanDraft?
    /// The id of the saved map of the place, to update the scan later (see `RoomDraftStore` in the app).
    public var mapId: String?
    public var geo: ScanGeo?
    /// The room before its last update (HomeSku keeps it to undo an update).
    public var previous: RoomData?
    public var delivery: ScanDelivery?
    public var groupId: String?

    public init(
        id: String, name: String, capturedAt: String, kind: SceneKind, room: RoomData, draft: ScanDraft? = nil,
        mapId: String? = nil, geo: ScanGeo? = nil, groupId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.capturedAt = capturedAt
        self.source = "roomplan"
        self.kind = kind
        self.room = room
        self.draft = draft
        self.mapId = mapId
        self.geo = geo
        self.groupId = groupId
    }

    public static let maxName = 120

    /// Reads a kept scan the way HomeSku's `parseLibraryScan` does: the id, name, date and room must be right; the rest is
    /// read when it is valid and dropped otherwise, so an odd field never loses a scan.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        guard Library.isLibraryId(id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "\"id\" is not a valid scan id.")
        }
        let name = try c.decode(String.self, forKey: .name)
        guard name.count <= Self.maxName else {
            throw DecodingError.dataCorruptedError(
                forKey: .name, in: c, debugDescription: "\"name\" must be a string of at most 120 characters.")
        }
        let capturedAt = try c.decode(String.self, forKey: .capturedAt)
        guard Library.isDate(capturedAt) else {
            throw DecodingError.dataCorruptedError(forKey: .capturedAt, in: c, debugDescription: "\"capturedAt\" must be a date.")
        }
        self.id = id
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "Scan" : trimmed
        self.capturedAt = capturedAt
        // Made by an iPhone: a RoomPlan scan, whatever the file says.
        self.source = "roomplan"
        self.kind = (try? c.decode(SceneKind.self, forKey: .kind)) == .outdoor ? .outdoor : .indoor
        self.room = try c.decode(RoomData.self, forKey: .room)
        if let draft = try? c.decodeIfPresent(LenientDraft.self, forKey: .draft), !draft.id.isEmpty {
            self.draft = ScanDraft(id: draft.id, segments: draft.segments ?? 1, resumable: draft.resumable == true)
        }
        if let mapId = try? c.decodeIfPresent(String.self, forKey: .mapId), !mapId.isEmpty { self.mapId = mapId }
        self.geo = (try? c.decodeIfPresent(ScanGeo.self, forKey: .geo)).flatMap { $0.validated }
        self.previous = try? c.decodeIfPresent(RoomData.self, forKey: .previous)
        self.delivery = try? c.decodeIfPresent(ScanDelivery.self, forKey: .delivery)
        if let groupId = try? c.decodeIfPresent(String.self, forKey: .groupId), Library.isLibraryId(groupId) {
            self.groupId = groupId
        }
    }

    private struct LenientDraft: Decodable {
        let id: String
        let segments: Int?
        let resumable: Bool?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            segments = (try? c.decodeIfPresent(Double.self, forKey: .segments)).flatMap { $0.map { Int($0) } }
            resumable = try? c.decodeIfPresent(Bool.self, forKey: .resumable)
        }

        enum CodingKeys: String, CodingKey { case id, segments, resumable }
    }
}

/// A folder of the library. It exists even when empty (it is made before scanning into it); deleting it keeps its scans,
/// without a group.
public struct ScanGroup: Codable, Equatable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var createdAt: String

    public init(id: String, name: String, createdAt: String) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }

    public static let maxName = 60
}

/// What the scan screen hands back.
public struct ScanReport: Equatable, Sendable {
    public enum Status: String, Sendable {
        case complete
        case paused
    }

    public var room: RoomData
    public var status: Status
    /// Set when the scan was set aside: the draft to resume.
    public var draftId: String?
    /// Set when the finished scan's place was saved and it can be updated later.
    public var mapId: String?
    public var resumable: Bool
    public var segments: Int
    /// Parts too short to use, left out.
    public var skipped: Int
    public var geo: ScanGeo?

    public init(
        room: RoomData, status: Status, draftId: String? = nil, mapId: String? = nil, resumable: Bool = false,
        segments: Int = 1, skipped: Int = 0, geo: ScanGeo? = nil
    ) {
        self.room = room
        self.status = status
        self.draftId = draftId
        self.mapId = mapId
        self.resumable = resumable
        self.segments = segments
        self.skipped = skipped
        self.geo = geo
    }

    /// The draft of a paused scan; nothing for a finished one.
    public var draft: ScanDraft? {
        guard status == .paused, let draftId else { return nil }
        return ScanDraft(id: draftId, segments: segments, resumable: resumable)
    }
}

/// A line of the library list: what a scan holds, without reading the room again at every redraw.
public struct ScanSummary: Equatable, Sendable {
    public var walls: Int
    public var objects: Int
    /// Floor area (ground area outdoors) in m², to 0.1, when the room could be read. Outdoors too, unlike HomeSku's
    /// list: the scan's details show that area, so its row says the same.
    public var area: Double?

    public init(_ scan: RoomScan) {
        walls = scan.room.walls.count
        objects = scan.room.objects.count
        let analysis = analyzeRoom(scan.room, kind: scan.kind)
        if !analysis.empty && analysis.floorArea > 0 { area = (analysis.floorArea * 10).rounded() / 10 }
    }
}

/// The library in memory: scans (most recent first) and groups (in the order they were made), with every change the
/// app makes to them. Pure values: `LibraryStore` writes them to disk.
public struct Library: Equatable, Sendable {
    public private(set) var scans: [RoomScan]
    public private(set) var groups: [ScanGroup]

    public static let maxGroups = 100

    public init(scans: [RoomScan] = [], groups: [ScanGroup] = []) {
        self.scans = Library.byRecent(scans)
        self.groups = groups
    }

    // MARK: rules shared with HomeSku

    public static func isLibraryId(_ value: String) -> Bool {
        value.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil
    }

    /// `s` + the time in base 36 + 6 random base-36 characters, like HomeSku's `newLibraryId`.
    public static func newId(now: Date = Date()) -> String {
        let ms = UInt64(max(0, now.timeIntervalSince1970 * 1000))
        let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        let random = String((0..<6).map { _ in alphabet[Int.random(in: 0..<36)] })
        return "s" + String(ms, radix: 36) + random
    }

    /// A date as JavaScript writes it (`2026-12-20T09:41:07.123Z`).
    public static func timestamp(_ date: Date = Date()) -> String {
        isoWithMilliseconds().string(from: date)
    }

    static func isDate(_ value: String) -> Bool {
        value.count <= 40 && (isoWithMilliseconds().date(from: value) ?? isoPlain().date(from: value)) != nil
    }

    private static func isoWithMilliseconds() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }

    private static func isoPlain() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }

    /// The first default name not taken yet, counting from the number of scans + 1 (`Room 4`, `Pièce 5`...).
    public static func nextName(_ scans: [RoomScan], _ nameOf: (Int) -> String) -> String {
        let taken = Set(scans.map { $0.name.trimmingCharacters(in: .whitespaces).lowercased() })
        var n = scans.count + 1
        while taken.contains(nameOf(n).lowercased()) { n += 1 }
        return nameOf(n)
    }

    static func byRecent(_ scans: [RoomScan]) -> [RoomScan] {
        // Stable: two scans of the same millisecond keep their order.
        scans.enumerated().sorted { l, r in
            l.element.capturedAt != r.element.capturedAt ? l.element.capturedAt > r.element.capturedAt : l.offset < r.offset
        }.map(\.element)
    }

    // MARK: reading

    public func scan(_ id: String) -> RoomScan? { scans.first { $0.id == id } }

    public func group(_ id: String) -> ScanGroup? { groups.first { $0.id == id } }

    /// The scans of a group, or (`nil`) those in no group that still exists.
    public func scans(in groupId: String?) -> [RoomScan] {
        let known = Set(groups.map(\.id))
        return scans.filter { scan in
            if let groupId { return scan.groupId == groupId }
            return scan.groupId.map { !known.contains($0) } ?? true
        }
    }

    // MARK: scans

    /// A scan the screen just made: finished, it is ready to export; set aside, it keeps its draft and resumes from the list.
    public func newScan(
        from report: ScanReport, id: String, name: String, kind: SceneKind, groupId: String?, capturedAt: String
    ) -> RoomScan {
        let group = groupId.flatMap { id in groups.contains { $0.id == id } ? id : nil }
        return RoomScan(
            id: id, name: name, capturedAt: capturedAt, kind: kind, room: report.room, draft: report.draft,
            mapId: report.mapId, geo: report.geo, groupId: group)
    }

    /// Adds a scan, or replaces the one with the same id.
    public mutating func put(_ scan: RoomScan) {
        scans = Library.byRecent([scan] + scans.filter { $0.id != scan.id })
    }

    public mutating func remove(_ id: String) {
        scans.removeAll { $0.id == id }
    }

    /// The resumed scan: its room is everything the scan holds now (earlier parts included); it is finished unless paused again.
    public static func resumed(_ scan: RoomScan, with report: ScanReport) -> RoomScan {
        var next = scan
        next.room = report.room
        next.draft = report.draft
        if let mapId = report.mapId { next.mapId = mapId }
        return next
    }

    /// A paused scan kept as it is: it becomes a finished scan (it can no longer be resumed).
    public static func keptAsIs(_ scan: RoomScan) -> RoomScan {
        var next = scan
        next.draft = nil
        return next
    }

    /// The renamed scan, or nil when the name is empty or unchanged.
    public static func renamed(_ scan: RoomScan, to name: String) -> RoomScan? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RoomScan.maxName))
        guard !trimmed.isEmpty, trimmed != scan.name else { return nil }
        var next = scan
        next.name = trimmed
        return next
    }

    /// The scan moved to a group (`nil`: no group), or nil when nothing changes or the group does not exist.
    public func moved(_ scan: RoomScan, to groupId: String?) -> RoomScan? {
        if let groupId, group(groupId) == nil { return nil }
        guard scan.groupId != groupId else { return nil }
        var next = scan
        next.groupId = groupId
        return next
    }

    // MARK: groups

    /// The groups with a new, empty one at the end; nil when the name is empty or there are too many groups.
    public func addingGroup(named name: String, id: String, createdAt: String) -> [ScanGroup]? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ScanGroup.maxName))
        guard !trimmed.isEmpty, groups.count < Library.maxGroups else { return nil }
        return groups + [ScanGroup(id: id, name: trimmed, createdAt: createdAt)]
    }

    public func renamingGroup(_ id: String, to name: String) -> [ScanGroup]? {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ScanGroup.maxName))
        guard !trimmed.isEmpty, group(id) != nil else { return nil }
        return groups.map { $0.id == id ? ScanGroup(id: id, name: trimmed, createdAt: $0.createdAt) : $0 }
    }

    public mutating func setGroups(_ groups: [ScanGroup]) {
        self.groups = groups
    }

    /// Reads the kept groups: an empty or too long name, an id that could leave the folder, a duplicate are dropped.
    public static func parseGroups(_ data: Data) -> [ScanGroup] {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        var seen = Set<String>()
        var groups: [ScanGroup] = []
        for entry in raw.prefix(maxGroups) {
            guard let dict = entry as? [String: Any], let id = dict["id"] as? String, isLibraryId(id), !seen.contains(id),
                  let name = dict["name"] as? String else { continue }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, name.count <= ScanGroup.maxName else { continue }
            seen.insert(id)
            let created = (dict["createdAt"] as? String).flatMap { isDate($0) ? $0 : nil } ?? "1970-01-01T00:00:00.000Z"
            groups.append(ScanGroup(id: id, name: trimmed, createdAt: created))
        }
        return groups
    }
}
