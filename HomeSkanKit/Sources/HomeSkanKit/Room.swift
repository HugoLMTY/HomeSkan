import Foundation

// A room as RoomPlan saw it, in the JSON shape HomeSku and Seedar read and write (`src/lib/room/types.ts` there).
// Every length is in metres. A transform is a 4x4 matrix flattened column by column (16 numbers), in ARKit's
// world frame: Y up, the floor plan is (x, z).

/// A wall, door, window or opening. `dimensions` is [width, height, depth].
public struct Surface: Codable, Equatable, Sendable {
    public var id: String
    public var dimensions: [Double]
    public var transform: [Double]
    /// Doors only: whether RoomPlan saw the door open.
    public var isOpen: Bool?

    public init(id: String, dimensions: [Double], transform: [Double], isOpen: Bool? = nil) {
        self.id = id
        self.dimensions = dimensions
        self.transform = transform
        self.isOpen = isOpen
    }
}

/// A piece of furniture RoomPlan recognised: a box with a category (`sofa`, `table`, `storage`...).
public struct RoomObject: Codable, Equatable, Sendable {
    public var id: String
    public var category: String
    public var dimensions: [Double]
    public var transform: [Double]

    public init(id: String, category: String, dimensions: [Double], transform: [Double]) {
        self.id = id
        self.category = category
        self.dimensions = dimensions
        self.transform = transform
    }
}

/// An object RoomPlan does not recognise, tagged by hand during the scan (a floor lamp, a plant, a rug).
/// `at` is the point aimed at, `end` the other end for long objects, `look` the horizontal direction the
/// phone was facing (x, z).
public struct ScanTag: Codable, Equatable, Sendable {
    public var id: String
    public var type: String
    public var at: [Double]
    public var end: [Double]?
    public var look: [Double]

    public init(id: String, type: String, at: [Double], end: [Double]? = nil, look: [Double]) {
        self.id = id
        self.type = type
        self.at = at
        self.end = end
        self.look = look
    }
}

/// Everything a scan captured.
public struct RoomData: Codable, Equatable, Sendable {
    public var walls: [Surface]
    public var doors: [Surface]
    public var windows: [Surface]
    public var openings: [Surface]
    public var objects: [RoomObject]
    public var tags: [ScanTag]?

    public init(
        walls: [Surface] = [], doors: [Surface] = [], windows: [Surface] = [], openings: [Surface] = [],
        objects: [RoomObject] = [], tags: [ScanTag]? = nil
    ) {
        self.walls = walls
        self.doors = doors
        self.windows = windows
        self.openings = openings
        self.objects = objects
        self.tags = tags
    }

    public static let maxTags = 300

    /// Lenient like HomeSku's `parseRoomData`: a missing list is empty, a wrapping `{ room: ... }` is opened,
    /// and a tag that does not read is left out instead of losing the whole room. A surface or an object
    /// that does not read is an error: the room would be wrong without it.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let wrapped = try? decoder.container(keyedBy: Wrapper.self),
           wrapped.contains(.room), !container.contains(.walls), !container.contains(.objects) {
            self = try wrapped.decode(RoomData.self, forKey: .room)
            return
        }
        let known: [CodingKeys] = [.walls, .doors, .windows, .openings, .objects]
        guard known.contains(where: { container.contains($0) }) else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "No walls, doors, windows or objects found: this is not a room scan."))
        }
        walls = try container.decodeIfPresent([Surface].self, forKey: .walls) ?? []
        doors = try container.decodeIfPresent([Surface].self, forKey: .doors) ?? []
        windows = try container.decodeIfPresent([Surface].self, forKey: .windows) ?? []
        openings = try container.decodeIfPresent([Surface].self, forKey: .openings) ?? []
        objects = try container.decodeIfPresent([RoomObject].self, forKey: .objects) ?? []
        for surface in walls + doors + windows + openings {
            try Self.check(surface.dimensions, surface.transform, decoder)
        }
        for object in objects {
            try Self.check(object.dimensions, object.transform, decoder)
        }
        let lenient = (try? container.decodeIfPresent([Lenient<ScanTag>].self, forKey: .tags)) ?? nil
        let read = Self.validTags(lenient?.compactMap(\.value) ?? [])
        tags = read.isEmpty ? nil : read
    }

    private enum Wrapper: String, CodingKey { case room }

    private static func check(_ dimensions: [Double], _ transform: [Double], _ decoder: Decoder) throws {
        guard dimensions.count >= 3, transform.count >= 16,
              dimensions.allSatisfy(\.isFinite), transform.allSatisfy(\.isFinite) else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "A surface or an object needs 3 dimensions and 16 transform numbers."))
        }
    }

    /// The same rules as HomeSku's `parseScanTags`: a safe id, a known shape of type, finite points, no duplicate.
    static func validTags(_ tags: [ScanTag]) -> [ScanTag] {
        var seen = Set<String>()
        var kept: [ScanTag] = []
        for tag in tags {
            if kept.count >= maxTags { break }
            guard tag.id.range(of: "^[A-Za-z0-9_-]{1,40}$", options: .regularExpression) != nil,
                  tag.type.range(of: "^[a-z0-9-]{1,40}$", options: .regularExpression) != nil,
                  !seen.contains(tag.id),
                  tag.at.count >= 3, tag.at.prefix(3).allSatisfy(\.isFinite),
                  tag.look.count >= 2, tag.look.prefix(2).allSatisfy(\.isFinite) else { continue }
            seen.insert(tag.id)
            var clean = tag
            clean.at = Array(tag.at.prefix(3))
            clean.look = Array(tag.look.prefix(2))
            if let end = tag.end, end.count >= 3, end.prefix(3).allSatisfy(\.isFinite) {
                clean.end = Array(end.prefix(3))
            } else {
                clean.end = nil
            }
            kept.append(clean)
        }
        return kept
    }

    /// Whether the scan holds anything at all.
    public var isEmpty: Bool {
        walls.isEmpty && doors.isEmpty && windows.isEmpty && openings.isEmpty && objects.isEmpty && (tags ?? []).isEmpty
    }
}

/// Decodes a value, or nothing when it does not read: one broken entry of a list must not hide the others.
struct Lenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Indoor scans have a ceiling and a volume; outdoor ones (a garden, a terrace) only have the ground.
public enum SceneKind: String, Codable, Sendable, CaseIterable {
    case indoor
    case outdoor
}

/// Where the phone was when the scan started (GPS) and which way it faced (compass), to place the building on a map.
public struct ScanGeo: Codable, Equatable, Sendable {
    public var lat: Double
    public var lon: Double
    public var accuracy: Double
    public var bearing: Double?
    public var bearingAccuracy: Double?

    public init(lat: Double, lon: Double, accuracy: Double, bearing: Double? = nil, bearingAccuracy: Double? = nil) {
        self.lat = lat
        self.lon = lon
        self.accuracy = accuracy
        self.bearing = bearing
        self.bearingAccuracy = bearingAccuracy
    }

    /// Reads what the scan screen gives, the way HomeSku's `parseScanGeo` does: an impossible position is no position,
    /// numbers are rounded (6 digits for degrees, 1 for metres and degrees of bearing).
    public static func parse(_ value: Any?) -> ScanGeo? {
        guard let dict = value as? [String: Any],
              let lat = number(dict["lat"]), let lon = number(dict["lon"]), let accuracy = number(dict["accuracy"]),
              abs(lat) <= 90, abs(lon) <= 180, accuracy >= 0 else { return nil }
        var geo = ScanGeo(lat: round(lat, 6), lon: round(lon, 6), accuracy: round(min(accuracy, 100_000), 1))
        if let bearing = number(dict["bearing"]) {
            geo.bearing = round((bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360), 1)
            if let spread = number(dict["bearingAccuracy"]), spread >= 0 {
                geo.bearingAccuracy = round(min(spread, 360), 1)
            }
        }
        return geo
    }

    /// The same position read again with the rules of `parse`, or nil when it is impossible.
    public var validated: ScanGeo? {
        var dict: [String: Any] = ["lat": lat, "lon": lon, "accuracy": accuracy]
        if let bearing { dict["bearing"] = bearing }
        if let bearingAccuracy { dict["bearingAccuracy"] = bearingAccuracy }
        return ScanGeo.parse(dict)
    }

    private static func number(_ value: Any?) -> Double? {
        guard let d = (value as? NSNumber)?.doubleValue ?? (value as? Double) else { return nil }
        return d.isFinite ? d : nil
    }

    private static func round(_ value: Double, _ digits: Int) -> Double {
        let k = pow(10.0, Double(digits))
        return (value * k).rounded() / k
    }
}
