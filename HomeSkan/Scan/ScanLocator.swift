import ARKit
import CoreLocation
import Foundation

/// Where a new scan's world is on Earth: the GPS at the start of the scan, and the heading of that world. The app derives the building's place on the site map from them
/// (as in HomeSku's `src/lib/map/autoplace.ts`, which explains why these two measurements suffice with the geometry the LiDAR gives).
///
/// - **The world** of a scan is ARKit's: its origin is where the iPhone was when the session started, and its horizontal axes are oriented as it was then.
///   Nothing in it says where north is.
/// - **The heading**: several times during the first seconds, we read the direction the iPhone points on the compass (`CLHeading`, true north) and, at the same instant, the one
///   its camera points in ARKit's world. The difference between the two is the heading of the world's −Z axis (`ScanGeo.bearing`); we take their circular mean.
/// - **The position**: the best position (smallest error) received during those seconds.
///
/// Everything is optional: without location permission, signal or compass, the scan goes ahead as before and the building is placed by hand.
/// **Not yet tried on an iPhone** (the simulator has no LiDAR, GPS or compass): the sign of the heading and the direction `CLHeading` gives when the iPhone is held upright
/// need to be checked with a real compass (see CLAUDE.md, "Not yet verified on an iPhone").
final class ScanLocator: NSObject, CLLocationManagerDelegate {
    /// How long we listen after the scan starts (s): the position only matters for the world's origin, that is, where we started.
    private static let window: TimeInterval = 6
    /// A device held nearly vertical (camera toward the sky or the floor) has no horizontal direction: its compass says nothing useful.
    private static let minHorizontalForward: Float = 0.4

    private let manager = CLLocationManager()
    private weak var session: ARSession?
    private var best: CLLocation?
    private var heading: CLHeading?
    private var samples: [(bearing: Double, accuracy: Double)] = []
    private var timer: Timer?
    private var startedAt = Date()
    private var running = false

    /// Call once, on the main thread, when the scan session starts.
    func start(session: ARSession) {
        guard !running else { return }
        running = true
        self.session = session
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        // One degree of change is enough: we don't want to flood the main loop during a scan.
        manager.headingFilter = 1
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            beginUpdates()
        }
    }

    private func beginUpdates() {
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways else { return }
        startedAt = Date()
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func stopUpdates() {
        timer?.invalidate()
        timer = nil
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    /// One heading measurement: the compass and the camera, at the same instant.
    private func tick() {
        if Date().timeIntervalSince(startedAt) > Self.window {
            stopUpdates()
            return
        }
        guard let heading, heading.headingAccuracy >= 0,
              let frame = session?.currentFrame, case .normal = frame.camera.trackingState
        else { return }
        // Where the camera points, in ARKit's world: the camera's −Z axis.
        let t = frame.camera.transform
        let fx = -t.columns.2.x
        let fz = -t.columns.2.z
        guard (fx * fx + fz * fz).squareRoot() > Self.minHorizontalForward else { return }
        // The angle of that direction, clockwise from the world's −Z axis toward its +X axis (X is to the right of −Z).
        let cameraYaw = atan2(Double(fx), -Double(fz)) * 180 / .pi
        let compass = heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading
        // The heading of the world's −Z axis is the camera's heading minus the angle by which the camera is turned from it.
        samples.append((bearing: Self.normalized(compass - cameraYaw), accuracy: heading.headingAccuracy))
    }

    /// What the measurement produced, in the `ScanGeo` format (shared with HomeSku, `src/lib/room/scan-geo.ts`), or `nil` without a position. Stops listening.
    func result() -> [String: Any]? {
        stopUpdates()
        guard let location = best, location.horizontalAccuracy >= 0 else { return nil }
        var geo: [String: Any] = [
            "lat": location.coordinate.latitude,
            "lon": location.coordinate.longitude,
            "accuracy": location.horizontalAccuracy,
        ]
        if let mean = Self.circularMean(samples.map { $0.bearing }) {
            geo["bearing"] = mean.angle
            // The heading error: the larger of what the compass reports and the spread of our measurements.
            let announced = samples.map { $0.accuracy }.reduce(0, +) / Double(samples.count)
            geo["bearingAccuracy"] = max(announced, mean.spread)
        }
        return geo
    }

    /// An angle in degrees brought into [0, 360[.
    private static func normalized(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// The circular mean of angles in degrees (the mean of 359° and 1° is 0°, not 180°) and their spread (the circular standard deviation, in degrees). `nil` without measurements.
    static func circularMean(_ degrees: [Double]) -> (angle: Double, spread: Double)? {
        guard !degrees.isEmpty else { return nil }
        let sinSum = degrees.map { sin($0 * .pi / 180) }.reduce(0, +)
        let cosSum = degrees.map { cos($0 * .pi / 180) }.reduce(0, +)
        let n = Double(degrees.count)
        let length = min(1, (sinSum * sinSum + cosSum * cosSum).squareRoot() / n)
        // Angles that cancel out (half to the north, half to the south) have no mean: we don't guess.
        guard length > 0.05 else { return nil }
        let angle = normalized(atan2(sinSum, cosSum) * 180 / .pi)
        let spread = (-2 * log(length)).squareRoot() * 180 / .pi
        return (angle, spread)
    }

    // MARK: - CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations where location.horizontalAccuracy >= 0 {
            // A position more than a few seconds old is from before the scan: we don't want it.
            guard abs(location.timestamp.timeIntervalSinceNow) < 10 else { continue }
            if best == nil || location.horizontalAccuracy < best!.horizontalAccuracy { best = location }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        heading = newHeading
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Permission has just been granted (the system dialog appeared while the scan was starting): we listen from now on.
        if running, timer == nil { beginUpdates() }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // No signal for now: we keep what we have, the scan doesn't depend on the position.
    }

    /// Never the system's calibration dialog: it would cover the scan screen.
    func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }
}
