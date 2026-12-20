import XCTest
@testable import HomeSkanKit

private func assertNear(_ a: [Pt], _ b: [Pt], file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, "point count", file: file, line: line)
    for (p, q) in zip(a, b) {
        XCTAssertLessThan(hypot(p.x - q.x, p.y - q.y), 1e-9, "\(p) ≠ \(q)", file: file, line: line)
    }
}

final class GeometryTests: XCTestCase {
    private let square = [Pt(x: 0, y: 0), Pt(x: 4, y: 0), Pt(x: 4, y: 3), Pt(x: 0, y: 3)]

    func testAGrownOutlineMovesEverySideOutwardsWhicheverWayItTurns() {
        let grown = [Pt(x: -0.5, y: -0.5), Pt(x: 4.5, y: -0.5), Pt(x: 4.5, y: 3.5), Pt(x: -0.5, y: 3.5)]
        assertNear(growPolygon(square, 0.5), grown)
        assertNear(growPolygon(Array(square.reversed()), 0.5), Array(grown.reversed()))
        XCTAssertGreaterThan(abs(signedArea(growPolygon(square, 0.5))), abs(signedArea(square)))
    }

    func testAnLShapedOutlineKeepsItsInnerCornerAndASharpSpikeIsCutShort() {
        let l = [Pt(x: 0, y: 0), Pt(x: 4, y: 0), Pt(x: 4, y: 2), Pt(x: 2, y: 2), Pt(x: 2, y: 4), Pt(x: 0, y: 4)]
        // The reflex corner (2, 2) moves diagonally into the hollow of the L.
        assertNear([growPolygon(l, 0.1)[3]], [Pt(x: 2.1, y: 2.1)])
        let spike = [Pt(x: 0, y: 0), Pt(x: 10, y: 0.2), Pt(x: 0, y: 0.4)]
        let tip = growPolygon(spike, 0.1)[1]
        XCTAssertLessThanOrEqual(hypot(tip.x - 10, tip.y - 0.2), 0.2 + 1e-9)
    }

    func testAnOutlineWithRepeatedPointsOrNoAreaIsLeftAloneOrCleaned() {
        XCTAssertEqual(growPolygon([Pt(x: 0, y: 0), Pt(x: 1, y: 0)], 0.2).count, 2)
        XCTAssertEqual(growPolygon(square + [Pt(x: 0, y: 3)], 0.2).count, 4)
        XCTAssertEqual(growPolygon(square, 0), square)
    }

    func testSignedAreaPerimeterAndTurnAngle() {
        XCTAssertEqual(signedArea(square), 12, accuracy: 1e-12)
        XCTAssertEqual(signedArea(square.reversed()), -12, accuracy: 1e-12)
        XCTAssertEqual(polygonPerimeter(square), 14, accuracy: 1e-12)
        XCTAssertEqual(turnAngle(Pt(x: 0, y: 0), Pt(x: 1, y: 0), Pt(x: 1, y: 1)), Double.pi / 2, accuracy: 1e-12)
        XCTAssertEqual(turnAngle(Pt(x: 0, y: 0), Pt(x: 1, y: 0), Pt(x: 2, y: 0)), 0, accuracy: 1e-12)
    }

    func testUnitRotateAndOperators() {
        XCTAssertEqual(unit(Pt(x: 3, y: 4)), Pt(x: 0.6, y: 0.8))
        XCTAssertEqual(unit(Pt(x: 0, y: 0)), Pt(x: 1, y: 0), "no direction falls back to +x")
        let r = rotate(Pt(x: 1, y: 0), Double.pi / 2)
        XCTAssertEqual(r.x, 0, accuracy: 1e-12)
        XCTAssertEqual(r.y, 1, accuracy: 1e-12)
        XCTAssertEqual(Pt(x: 1, y: 2) + Pt(x: 3, y: 4) - Pt(x: 1, y: 1), Pt(x: 3, y: 5))
        XCTAssertEqual(Pt(x: 1, y: 2) * 3, Pt(x: 3, y: 6))
    }

    func testDistanceToASegmentAndLineIntersection() {
        let a = Pt(x: 0, y: 0), b = Pt(x: 4, y: 0)
        XCTAssertEqual(distToSegment(Pt(x: 2, y: 3), a, b), 3, accuracy: 1e-12)
        XCTAssertEqual(distToSegment(Pt(x: 7, y: 4), a, b), 5, accuracy: 1e-12, "beyond the end, the end counts")
        XCTAssertEqual(distToSegment(Pt(x: 1, y: 1), a, a), hypot(1, 1), accuracy: 1e-12, "a point-sized segment")
        let hit = lineIntersection(Pt(x: 0, y: 0), Pt(x: 1, y: 0), Pt(x: 2, y: -1), Pt(x: 0, y: 1))
        XCTAssertEqual(hit, Pt(x: 2, y: 0))
        XCTAssertNil(lineIntersection(Pt(x: 0, y: 0), Pt(x: 1, y: 0), Pt(x: 0, y: 1), Pt(x: 2, y: 0)), "parallel lines")
    }

    func testConvexHullAndMedian() {
        let points = [Pt(x: 0, y: 0), Pt(x: 2, y: 0), Pt(x: 1, y: 1), Pt(x: 2, y: 2), Pt(x: 0, y: 2), Pt(x: 1, y: 0)]
        let hull = convexHull(points)
        XCTAssertEqual(hull.count, 4)
        XCTAssertEqual(abs(signedArea(hull)), 4, accuracy: 1e-12)
        XCTAssertEqual(median([]), 0)
        XCTAssertEqual(median([3, 1, 2]), 2)
        XCTAssertEqual(median([4, 1, 2, 3]), 2.5)
    }

    func testWallSegmentAndObjectFootprint() {
        // A 4 m wide wall centred at (1, 2) in the plan (x, z), its local x pointing along world +z.
        let transform: [Double] = [0, 0, 1, 0, 0, 1, 0, 0, -1, 0, 0, 0, 1, 1.25, 2, 1]
        let wall = Surface(id: "w", dimensions: [4, 2.5, 0.05], transform: transform)
        let seg = surfaceSegment(wall)
        XCTAssertEqual(seg.length, 4)
        XCTAssertEqual(seg.center, Pt(x: 1, y: 2))
        XCTAssertEqual(seg.a, Pt(x: 1, y: 0))
        XCTAssertEqual(seg.b, Pt(x: 1, y: 4))
        let box = RoomObject(id: "o", category: "table", dimensions: [2, 1, 1], transform: transform)
        XCTAssertEqual(abs(signedArea(footprintCorners(box))), 2, accuracy: 1e-12)
    }
}
