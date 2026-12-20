import ARKit
import AVFoundation

/// The iPhone's torch during a scan (a cellar, an attic without electricity): the one on the camera ARKit uses, switched fully on or
/// off. ARKit (and RoomPlan through it) may reset it when its session (re)starts: the scan screen then turns it back on (`reapply`).
/// **Not verified on an iPhone** (the simulator has no torch).
@available(iOS 16.0, *)
enum ScanTorch {
    /// ARKit's primary camera, the one that carries the torch; failing that, the wide-angle back camera.
    private static var device: AVCaptureDevice? {
        ARWorldTrackingConfiguration.configurableCaptureDeviceForPrimaryCamera
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    /// The iPhone has a torch (a LiDAR model always has one; it can be unavailable for a while if it overheats).
    static var exists: Bool { device?.hasTorch == true }

    /// Turns the torch on or off. False if that was not possible (no torch, unavailable, camera busy).
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        guard let device, device.hasTorch else { return false }
        if on && !device.isTorchAvailable { return false }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if on {
                try device.setTorchModeOn(level: AVCaptureDevice.maxAvailableTorchLevel)
            } else if device.torchMode != .off {
                device.torchMode = .off
            }
            return true
        } catch {
            return false
        }
    }

    /// Is the torch really on (ARKit may have turned it off)?
    static var isOn: Bool { device?.torchMode == .on }
}
