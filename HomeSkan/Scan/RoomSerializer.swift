import Foundation
import RoomPlan
import simd

/// Converts a `CapturedRoom` into simple JSON, read by HomeSkanKit's `RoomData` (the format stays compatible with HomeSku).
///
/// Deliberately independent of Apple's `Codable` encoding (which changes from one iOS version
/// to the next): everything is a `Double`, matrices are flat (16 values, column by column).
@available(iOS 16.0, *)
enum RoomSerializer {
    static func serialize(_ room: CapturedRoom) -> [String: Any] {
        serialize(
            walls: room.walls, doors: room.doors, windows: room.windows, openings: room.openings, objects: room.objects)
    }

    /// Several parts of the same place, merged by `StructureBuilder`.
    @available(iOS 17.0, *)
    static func serialize(_ structure: CapturedStructure) -> [String: Any] {
        serialize(
            walls: structure.walls, doors: structure.doors, windows: structure.windows,
            openings: structure.openings, objects: structure.objects)
    }

    private static func serialize(
        walls: [CapturedRoom.Surface], doors: [CapturedRoom.Surface], windows: [CapturedRoom.Surface],
        openings: [CapturedRoom.Surface], objects: [CapturedRoom.Object]
    ) -> [String: Any] {
        [
            "walls": walls.map(surface),
            "doors": doors.map(door),
            "windows": windows.map(surface),
            "openings": openings.map(surface),
            "objects": objects.map(object)
        ]
    }

    private static func surface(_ surface: CapturedRoom.Surface) -> [String: Any] {
        [
            "id": surface.identifier.uuidString,
            "dimensions": vector(surface.dimensions),
            "transform": matrix(surface.transform)
        ]
    }

    private static func door(_ door: CapturedRoom.Surface) -> [String: Any] {
        var json = surface(door)
        if case .door(let isOpen) = door.category {
            json["isOpen"] = isOpen
        }
        return json
    }

    private static func object(_ object: CapturedRoom.Object) -> [String: Any] {
        [
            "id": object.identifier.uuidString,
            "category": name(of: object.category),
            "dimensions": vector(object.dimensions),
            "transform": matrix(object.transform)
        ]
    }

    private static func vector(_ v: simd_float3) -> [Double] {
        [Double(v.x), Double(v.y), Double(v.z)]
    }

    private static func matrix(_ m: simd_float4x4) -> [Double] {
        [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { column in
            [Double(column.x), Double(column.y), Double(column.z), Double(column.w)]
        }
    }

    private static func name(of category: CapturedRoom.Object.Category) -> String {
        switch category {
        case .bathtub: return "bathtub"
        case .bed: return "bed"
        case .chair: return "chair"
        case .dishwasher: return "dishwasher"
        case .fireplace: return "fireplace"
        case .oven: return "oven"
        case .refrigerator: return "refrigerator"
        case .sink: return "sink"
        case .sofa: return "sofa"
        case .stairs: return "stairs"
        case .storage: return "storage"
        case .stove: return "stove"
        case .table: return "table"
        case .television: return "television"
        case .toilet: return "toilet"
        case .washerDryer: return "washerDryer"
        @unknown default: return "unknown"
        }
    }
}
