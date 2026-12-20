import HomeSkanKit
import SceneKit
import SwiftUI

/// The room in 3D, built from the same volumes as the STL export (so what you see is what you export), without its ceiling so
/// the inside shows. Drag to turn around it, pinch to zoom.
struct RoomPreview: View {
    /// Built once per screen: a redraw of the screen around it keeps the scene, and where the user turned the camera.
    @State private var scene: SCNScene?

    init(analysis: RoomAnalysis) {
        _scene = State(initialValue: RoomPreview.scene(for: analysis))
    }

    var body: some View {
        if let scene {
            SceneView(scene: scene, pointOfView: scene.rootNode.childNode(withName: "camera", recursively: false),
                      options: [.allowsCameraControl, .autoenablesDefaultLighting])
                .background(Theme.background)
        } else {
            ZStack {
                Theme.background
                Text(L("preview.empty")).font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
    }

    private static func color(_ group: SolidGroup) -> UIColor {
        switch group {
        case .walls: return UIColor(white: 0.82, alpha: 1)
        case .floor: return UIColor(red: 0.36, green: 0.39, blue: 0.42, alpha: 1)
        case .ceiling: return UIColor(white: 0.9, alpha: 1)
        case .doors: return UIColor(red: 0.66, green: 0.49, blue: 0.34, alpha: 1)
        case .windows: return UIColor(red: 0.56, green: 0.71, blue: 1, alpha: 0.45)
        case .furniture: return UIColor(red: 0.56, green: 0.71, blue: 1, alpha: 1)
        }
    }

    /// The volumes in metres, each group with its colour; a camera above one corner, looking at the middle. Nil for an empty room.
    static func scene(for analysis: RoomAnalysis) -> SCNScene? {
        let solids = buildSolids(analysis).filter { $0.group != .ceiling }
        guard !solids.isEmpty else { return nil }
        let scene = SCNScene()
        scene.background.contents = UIColor(Theme.background)

        var minimum = SCNVector3(Float.greatestFiniteMagnitude, Float.greatestFiniteMagnitude, Float.greatestFiniteMagnitude)
        var maximum = SCNVector3(-Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude)
        for group in [SolidGroup.floor, .walls, .doors, .windows, .furniture] {
            let triangles = solids.filter { $0.group == group }.flatMap(\.triangles)
            guard !triangles.isEmpty else { continue }
            var vertices: [SCNVector3] = []
            var normals: [SCNVector3] = []
            vertices.reserveCapacity(triangles.count * 3)
            normals.reserveCapacity(triangles.count * 3)
            for t in triangles {
                // STL is in millimetres; SceneKit works in metres. Flat shading: each face has its own normal.
                let a = SCNVector3(Float(t.a.x / 1000), Float(t.a.y / 1000), Float(t.a.z / 1000))
                let b = SCNVector3(Float(t.b.x / 1000), Float(t.b.y / 1000), Float(t.b.z / 1000))
                let c = SCNVector3(Float(t.c.x / 1000), Float(t.c.y / 1000), Float(t.c.z / 1000))
                let n = normal(a, b, c)
                vertices += [a, b, c]
                normals += [n, n, n]
                for v in [a, b, c] {
                    minimum = SCNVector3(min(minimum.x, v.x), min(minimum.y, v.y), min(minimum.z, v.z))
                    maximum = SCNVector3(max(maximum.x, v.x), max(maximum.y, v.y), max(maximum.z, v.z))
                }
            }
            let indices = (0..<Int32(vertices.count)).map { $0 }
            let geometry = SCNGeometry(
                sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
                elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
            let material = SCNMaterial()
            material.diffuse.contents = color(group)
            material.lightingModel = .physicallyBased
            material.roughness.contents = 0.9
            if group == .windows {
                material.transparency = 0.45
                material.isDoubleSided = true
            }
            geometry.materials = [material]
            scene.rootNode.addChildNode(SCNNode(geometry: geometry))
        }

        let center = SCNVector3((minimum.x + maximum.x) / 2, (minimum.y + maximum.y) / 2, (minimum.z + maximum.z) / 2)
        let span = max(maximum.x - minimum.x, maximum.z - minimum.z, 1)
        let camera = SCNNode()
        camera.name = "camera"
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 50
        camera.camera?.zNear = 0.05
        camera.position = SCNVector3(center.x + span * 0.55, center.y + span * 0.9, center.z + span * 0.85)
        camera.look(at: center)
        scene.rootNode.addChildNode(camera)
        return scene
    }

    private static func normal(_ a: SCNVector3, _ b: SCNVector3, _ c: SCNVector3) -> SCNVector3 {
        let u = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
        let v = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
        let n = SCNVector3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
        let length = (n.x * n.x + n.y * n.y + n.z * n.z).squareRoot()
        return length > 0 ? SCNVector3(n.x / length, n.y / length, n.z / length) : SCNVector3(0, 1, 0)
    }
}
