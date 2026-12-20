import Foundation

// The walls of a room as rectangles, the part of HomeSku's `room/scene.ts` the STL export needs. No hole has to be
// triangulated, so a door touching the floor or a window brushing the ceiling cannot produce a degenerate mesh.
//
// Each wall lives in its own frame: `u` along the wall (from `a` to `b`), `v` upwards, in metres. The plan is (x, y)
// with y down; the 3D export lays it on (X, Z) as it is, so nothing is mirrored.

/// Margin (m) kept between an opening and the end of a wall, so every piece stays a true rectangle.
private let wallEdgeMargin = 0.02
/// An opening narrower than this (m) is not drawn.
private let minHoleSize = 0.1

/// A rectangle of a wall, in the wall's own frame.
struct WallQuad: Equatable {
    var u0: Double
    var u1: Double
    var v0: Double
    var v1: Double
}

/// A retained opening of a wall: its box, to draw frames and panes.
struct WallHole: Equatable {
    /// Id of the scanned opening.
    var id: String
    var kind: OpeningKind
    var u0: Double
    var u1: Double
    var v0: Double
    var v1: Double
}

struct WallPanel {
    var id: String
    var letter: String
    var a: Pt
    var b: Pt
    var length: Double
    var height: Double
    /// The solid pieces of the wall: the wall minus its openings.
    var quads: [WallQuad]
    var holes: [WallHole]
}

/// Normal of the wall towards the inside of the room, in plan coordinates.
/// Walls of a closed room run clockwise (y down): the inside is on the right of a→b.
public func inwardNormal(_ a: Pt, _ b: Pt) -> Pt {
    let d = StlPlane.unit(StlPlane.sub(b, a))
    return Pt(x: -d.y, y: d.x)
}

/// The walls of the analysis as rectangles. Unlike HomeSku's version this one has no `imported`/`widened` parameters:
/// they serve the multi-room 3D scene, never the export.
func wallPanels(_ analysis: RoomAnalysis) -> [WallPanel] {
    analysis.walls.map { wall in
        let dir = StlPlane.unit(StlPlane.sub(wall.b, wall.a))
        let height = wall.height

        var holes: [WallHole] = []
        for o in analysis.openings where o.wall == wall.letter {
            let ua = StlPlane.dot(StlPlane.sub(o.a, wall.a), dir)
            let ub = StlPlane.dot(StlPlane.sub(o.b, wall.a), dir)
            let u0 = max(wallEdgeMargin, min(ua, ub))
            let u1 = min(wall.length - wallEdgeMargin, max(ua, ub))
            let v0 = max(0, o.sill)
            let v1 = min(height - wallEdgeMargin, o.sill + o.height)
            if u1 - u0 < minHoleSize || v1 - v0 < minHoleSize { continue }
            holes.append(WallHole(id: o.id, kind: o.kind, u0: u0, u1: u1, v0: v0, v1: v1))
        }

        // Openings that overlap make one single cut: their bounding box. (Stable sort, as in JavaScript.)
        let sorted = holes.enumerated().sorted { l, r in
            l.element.u0 != r.element.u0 ? l.element.u0 < r.element.u0 : l.offset < r.offset
        }.map(\.element)
        var cuts: [WallQuad] = []
        for h in sorted {
            if var last = cuts.last, h.u0 < last.u1 {
                last.u1 = max(last.u1, h.u1)
                last.v0 = min(last.v0, h.v0)
                last.v1 = max(last.v1, h.v1)
                cuts[cuts.count - 1] = last
            } else {
                cuts.append(WallQuad(u0: h.u0, u1: h.u1, v0: h.v0, v1: h.v1))
            }
        }

        var quads: [WallQuad] = []
        var cursor = 0.0
        for cut in cuts {
            if cut.u0 > cursor { quads.append(WallQuad(u0: cursor, u1: cut.u0, v0: 0, v1: height)) }
            if cut.v0 > 0.01 { quads.append(WallQuad(u0: cut.u0, u1: cut.u1, v0: 0, v1: cut.v0)) }
            if cut.v1 < height - 0.01 { quads.append(WallQuad(u0: cut.u0, u1: cut.u1, v0: cut.v1, v1: height)) }
            cursor = cut.u1
        }
        if cursor < wall.length { quads.append(WallQuad(u0: cursor, u1: wall.length, v0: 0, v1: height)) }

        return WallPanel(
            id: wall.id, letter: wall.letter, a: wall.a, b: wall.b, length: wall.length, height: height,
            quads: quads, holes: holes)
    }
}
