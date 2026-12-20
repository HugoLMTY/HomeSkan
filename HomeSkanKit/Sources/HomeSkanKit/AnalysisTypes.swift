import Foundation

// What reading a room gives: its floor plan, seen from above, turned so its long side runs along x.
// Same shape and field names as HomeSku's `RoomAnalysis` (`src/lib/room/types.ts`), so the JSON of one reads as
// the other. Lengths in metres, areas in square metres, angles in radians.

/// A point of the floor plan.
public struct Pt: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum OpeningKind: String, Codable, Sendable {
    case door
    case window
    case opening
}

public enum RoomShape: String, Codable, Sendable {
    case rectangular
    case square
    case lShaped = "l-shaped"
    case complex
    case irregular
    case unknown
}

public enum Placement: String, Codable, Sendable {
    case againstWall = "against-wall"
    case central
    case freeStanding = "free-standing"
}

public struct Bounds: Codable, Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }
}

/// A wall of the plan, from `a` to `b`, named by a letter (A is the top-most wall, then clockwise).
public struct PlanWall: Codable, Equatable, Sendable {
    public var id: String
    public var letter: String
    public var a: Pt
    public var b: Pt
    public var length: Double
    public var height: Double

    public init(id: String, letter: String, a: Pt, b: Pt, length: Double, height: Double) {
        self.id = id
        self.letter = letter
        self.a = a
        self.b = b
        self.length = length
        self.height = height
    }
}

/// A door, window or opening of the plan. `sill` is its height above the floor; `wall` the id of the wall it is in.
public struct PlanOpening: Codable, Equatable, Sendable {
    public var id: String
    public var kind: OpeningKind
    public var a: Pt
    public var b: Pt
    public var width: Double
    public var height: Double
    public var sill: Double
    public var wall: String?

    public init(id: String, kind: OpeningKind, a: Pt, b: Pt, width: Double, height: Double, sill: Double, wall: String?) {
        self.id = id
        self.kind = kind
        self.a = a
        self.b = b
        self.width = width
        self.height = height
        self.sill = sill
        self.wall = wall
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(a, forKey: .a)
        try c.encode(b, forKey: .b)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
        try c.encode(sill, forKey: .sill)
        try c.encode(wall, forKey: .wall)
    }
}

/// A piece of furniture on the plan: its footprint (four corners), size, height above the floor (`base`) and where it stands.
public struct PlanObject: Codable, Equatable, Sendable {
    public var id: String
    public var category: String
    public var corners: [Pt]
    public var center: Pt
    public var width: Double
    public var depth: Double
    public var height: Double
    public var base: Double
    public var footprint: Double
    public var floorStanding: Bool
    public var placement: Placement
    public var wall: String?

    public init(
        id: String, category: String, corners: [Pt], center: Pt, width: Double, depth: Double, height: Double,
        base: Double, footprint: Double, floorStanding: Bool, placement: Placement, wall: String?
    ) {
        self.id = id
        self.category = category
        self.corners = corners
        self.center = center
        self.width = width
        self.depth = depth
        self.height = height
        self.base = base
        self.footprint = footprint
        self.floorStanding = floorStanding
        self.placement = placement
        self.wall = wall
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(category, forKey: .category)
        try c.encode(corners, forKey: .corners)
        try c.encode(center, forKey: .center)
        try c.encode(width, forKey: .width)
        try c.encode(depth, forKey: .depth)
        try c.encode(height, forKey: .height)
        try c.encode(base, forKey: .base)
        try c.encode(footprint, forKey: .footprint)
        try c.encode(floorStanding, forKey: .floorStanding)
        try c.encode(placement, forKey: .placement)
        try c.encode(wall, forKey: .wall)
    }
}

public struct InventoryLine: Codable, Equatable, Sendable {
    public var category: String
    public var count: Int

    public init(category: String, count: Int) {
        self.category = category
        self.count = count
    }
}

public enum WarningCode: String, Codable, Sendable {
    case noWalls = "no-walls"
    case fewWalls = "few-walls"
    case openLoop = "open-loop"
    case ignoredWalls = "ignored-walls"
    case groundOnly = "ground-only"
}

public struct RoomWarning: Codable, Equatable, Sendable {
    public var code: WarningCode
    public var count: Int?

    public init(code: WarningCode, count: Int? = nil) {
        self.code = code
        self.count = count
    }
}

/// The reading of a room. `empty` is true when nothing usable was found (then most numbers are 0).
public struct RoomAnalysis: Codable, Equatable, Sendable {
    public var empty: Bool
    public var kind: SceneKind
    /// The turn (radians) applied to the scan so the room's long side runs along x.
    public var angle: Double

    public var outline: [Pt]
    /// Whether the walls close on themselves (otherwise the outline was completed or guessed).
    public var closed: Bool
    public var walls: [PlanWall]
    public var openings: [PlanOpening]
    public var objects: [PlanObject]
    public var inventory: [InventoryLine]

    public var floorArea: Double
    public var perimeter: Double
    public var ceilingHeight: Double
    public var volume: Double

    public var length: Double
    public var width: Double
    public var shape: RoomShape
    public var corners: Int

    public var furnitureArea: Double
    public var occupancy: Double
    public var freeArea: Double

    public var bounds: Bounds
    public var warnings: [RoomWarning]

    public init(
        empty: Bool, kind: SceneKind, angle: Double, outline: [Pt], closed: Bool, walls: [PlanWall],
        openings: [PlanOpening], objects: [PlanObject], inventory: [InventoryLine], floorArea: Double,
        perimeter: Double, ceilingHeight: Double, volume: Double, length: Double, width: Double, shape: RoomShape,
        corners: Int, furnitureArea: Double, occupancy: Double, freeArea: Double, bounds: Bounds,
        warnings: [RoomWarning]
    ) {
        self.empty = empty
        self.kind = kind
        self.angle = angle
        self.outline = outline
        self.closed = closed
        self.walls = walls
        self.openings = openings
        self.objects = objects
        self.inventory = inventory
        self.floorArea = floorArea
        self.perimeter = perimeter
        self.ceilingHeight = ceilingHeight
        self.volume = volume
        self.length = length
        self.width = width
        self.shape = shape
        self.corners = corners
        self.furnitureArea = furnitureArea
        self.occupancy = occupancy
        self.freeArea = freeArea
        self.bounds = bounds
        self.warnings = warnings
    }
}
