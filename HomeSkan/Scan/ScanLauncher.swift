import ARKit
import HomeSkanKit
import RoomPlan
import UIKit

/// Opens the full-screen scan screen (`RoomScanViewController`) above the app and waits for what it hands back.
/// What the Capacitor plugin of HomeSku's app did, without the web page: the same checks, the same errors.
@MainActor
enum ScanLauncher {
    /// Whether this iPhone can scan rooms (it needs a LiDAR scanner). Always false in the simulator.
    nonisolated static var isSupported: Bool { RoomCaptureSession.isSupported }

    /// A new scan, or with `draftId` the scan set aside under that id. Throws `ScanError` (`CANCELLED` when the user gives up,
    /// `UNSUPPORTED` without LiDAR, `DRAFT_NOT_FOUND` / `NOT_RESUMABLE` for a draft that is gone or has no map, `SCAN_FAILED`).
    static func scan(draftId: String? = nil) async throws -> ScanReport {
        guard RoomCaptureSession.isSupported else {
            throw ScanError(code: "UNSUPPORTED", message: "This device has no LiDAR scanner.")
        }
        var rooms: [CapturedRoom] = []
        var worldMap: ARWorldMap?
        var tags: [ScanTag] = []
        if let draftId {
            guard let draft = try? RoomDraftStore.load(id: draftId) else {
                throw ScanError(code: "DRAFT_NOT_FOUND", message: "This scan was not saved on this device anymore.")
            }
            guard draft.worldMap != nil else {
                throw ScanError(code: "NOT_RESUMABLE", message: "The place of this scan was not recorded, so it cannot be continued.")
            }
            guard !draft.rooms.isEmpty else {
                throw ScanError(code: "DRAFT_NOT_FOUND", message: "This scan is finished: there is nothing left to continue.")
            }
            rooms = draft.rooms
            worldMap = draft.worldMap
            // A resume also gives back the objects tagged before the pause.
            tags = draft.tags
        }
        guard let presenter = topViewController() else {
            throw ScanError(code: "SCAN_FAILED", message: "There is no screen to present the scanner on.")
        }

        let outcome: ScanOutcome = try await withCheckedThrowingContinuation { continuation in
            let scanner = RoomScanViewController(
                resuming: rooms, worldMap: worldMap, draftId: draftId, updating: false, tags: tags, appearance: .app())
            scanner.modalPresentationStyle = .fullScreen
            scanner.onFinish = { result in
                presenter.dismiss(animated: true) {
                    switch result {
                    case .success(let outcome): continuation.resume(returning: outcome)
                    case .failure(let error): continuation.resume(throwing: error)
                    }
                }
            }
            presenter.present(scanner, animated: true)
        }
        return try report(of: outcome)
    }

    /// Deletes the files of a draft or of a place's map (parts and ARKit map). Nothing happens if they are already gone.
    static func discardFiles(_ id: String?) {
        guard let id else { return }
        RoomDraftStore.delete(id: id)
    }

    /// The screen's result read with HomeSkanKit's rules, like any room file.
    static func report(of outcome: ScanOutcome) throws -> ScanReport {
        let room: RoomData
        do {
            let data = try JSONSerialization.data(withJSONObject: outcome.room)
            room = try JSONDecoder().decode(RoomData.self, from: data)
        } catch {
            throw ScanError(code: "SCAN_FAILED", message: "The scan could not be read: \(error.localizedDescription)")
        }
        return ScanReport(
            room: room, status: outcome.draftId == nil ? .complete : .paused, draftId: outcome.draftId,
            mapId: outcome.mapId, resumable: outcome.resumable, segments: outcome.segments, skipped: outcome.skipped,
            geo: ScanGeo.parse(outcome.geo))
    }

    /// The view controller on top of everything: the scan screen goes above it.
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// The text to show for a scan error: the app's own words for the known codes, the screen's message otherwise.
func scanErrorText(_ error: Error) -> String {
    if let error = error as? ScanError {
        let key = "error.\(error.code)"
        let text = L(key)
        return text == key ? error.message : text
    }
    return error.localizedDescription
}
