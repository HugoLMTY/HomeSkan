import ARKit
import Foundation
import simd

/// An object RoomPlan does not recognise (a barrel, a barricade…), tagged by hand during the scan: you aim at its front face with the crosshair at the
/// centre of the preview, pick its type, and the LiDAR gives the aimed point in the scan's world. The app turns it into a placed object;
/// the format matches `ScanTag` in HomeSku's `src/lib/room/types.ts`.
struct ScanTag: Codable {
    let id: String
    let type: String
    /// The aimed point, on the front face (ARKit world, m).
    let at: [Double]
    /// The second point, for an object tagged by its two ends.
    var end: [Double]?
    /// Where the iPhone was looking, flattened (world x, z).
    let look: [Double]

    var json: [String: Any] {
        var json: [String: Any] = ["id": id, "type": type, "at": at, "look": look]
        if let end { json["end"] = end }
        return json
    }
}

/// What can be tagged: an identifier from the placed-object catalogue (`PROP_CATALOG`), its default name (the app passes its own,
/// `tag.<id>` in the texts), and whether it is tagged by its two ends (its width is then their distance).
struct TagKind {
    let id: String
    let fallback: String
    let twoPoints: Bool

    static let all: [TagKind] = [
        TagKind(id: "floor-lamp", fallback: "Floor lamp", twoPoints: false),
        TagKind(id: "plant", fallback: "Plant", twoPoints: false),
        TagKind(id: "rug", fallback: "Rug", twoPoints: true),
    ]
}

/// What the centre of the camera image is aimed at: the world point hit, and the flattened look direction.
enum ScanAim {
    /// Beyond this, an aimed point is no longer reliable (LiDAR reaches about 5 m).
    static let maxDistance: Float = 8

    static func aim(_ session: ARSession) -> (point: simd_float3, look: simd_float2)? {
        guard let frame = session.currentFrame, case .normal = frame.camera.trackingState else { return nil }
        let camera = frame.camera.transform
        let origin = simd_make_float3(camera.columns.3)
        // The camera looks along its −Z.
        let forward = -simd_normalize(simd_make_float3(camera.columns.2))
        let flat = simd_float2(forward.x, forward.z)
        guard simd_length(flat) > 0.05 else { return nil }
        let look = simd_normalize(flat)

        // Estimated geometry first (with LiDAR, the scene depth), then the planes already found.
        for target in [ARRaycastQuery.Target.estimatedPlane, .existingPlaneGeometry] {
            let query = ARRaycastQuery(origin: origin, direction: forward, allowing: target, alignment: .any)
            if let hit = session.raycast(query).first {
                let point = simd_make_float3(hit.worldTransform.columns.3)
                if simd_distance(point, origin) <= maxDistance { return (point, look) }
            }
        }
        return nil
    }
}

/// The tagged objects of a draft, kept next to its parts (`tags.json`, see `RoomDraftStore`).
enum ScanTagFile {
    static func encode(_ tags: [ScanTag]) throws -> Data {
        try JSONEncoder().encode(tags)
    }

    static func decode(_ data: Data?) -> [ScanTag] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([ScanTag].self, from: data)) ?? []
    }
}

extension simd_float3 {
    var doubles: [Double] { [Double(x), Double(y), Double(z)] }
}
