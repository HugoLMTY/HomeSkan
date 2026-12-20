import Foundation
import HomeSkanKit
import SwiftUI

/// The library the screens show: the scans kept on this iPhone and their groups, read once from disk, then changed in memory
/// and written at each change. A scan that could not be written stays in memory (and can be exported); "Try again" writes it.
@MainActor
final class LibraryModel: ObservableObject {
    struct Notice: Equatable {
        var text: String
        var isError = false
    }

    @Published private(set) var library = Library()
    /// What each scan holds (walls, furniture, area), by scan id: computed once per change, not at every redraw.
    @Published private(set) var summaries: [String: ScanSummary] = [:]
    @Published private(set) var loaded = false
    /// The scan screen is open (a new scan or a resumed one): only one at a time.
    @Published private(set) var scanning = false
    @Published var notice: Notice?
    /// The scan made but not written to disk.
    @Published private(set) var unsaved: String?
    /// Kept files this version could not read: left out of the list, but said instead of hidden.
    @Published private(set) var unreadable: (count: Int, reason: String)?

    let canScan = ScanLauncher.isSupported
    private let store: LibraryStore?

    init(store: LibraryStore? = try? LibraryStore.applicationSupport()) {
        self.store = store
    }

    func load() {
        guard !loaded else { return }
        defer { loaded = true }
        guard let store else {
            say(L("library.loadFailed"), error: true)
            return
        }
        let read = store.read()
        // What is already in memory (a scan made before the read ended) wins over the disk: it is more recent.
        var merged = read.library
        for scan in library.scans { merged.put(scan) }
        library = merged
        unreadable = read.unreadable > 0 ? (read.unreadable, read.reason ?? "") : nil
        refreshSummaries()
    }

    // MARK: reading

    func summary(_ scan: RoomScan) -> ScanSummary {
        summaries[scan.id] ?? ScanSummary(scan)
    }

    /// The line under a scan's name: date, area, walls, furniture.
    func facts(_ scan: RoomScan) -> String {
        let summary = summary(scan)
        var parts = [Self.dateText(scan.capturedAt)]
        if let area = summary.area { parts.append(Self.areaText(area)) }
        parts.append(L("facts.walls", n: summary.walls))
        if summary.objects > 0 { parts.append(L("facts.pieces", n: summary.objects)) }
        return parts.joined(separator: " · ")
    }

    // MARK: scanning

    /// A new scan. Finished, it is ready to export; set aside (pause), it resumes from the list. `groupId`: the group to keep it in.
    func capture(kind: SceneKind, groupId: String?) async {
        guard !scanning else { return }
        scanning = true
        notice = nil
        defer { scanning = false }
        do {
            let report = try await ScanLauncher.scan()
            let name = Library.nextName(library.scans) { n in
                L(kind == .outdoor ? "defaultName.outdoor" : "defaultName.room", ["n": String(n)])
            }
            let scan = library.newScan(
                from: report, id: Library.newId(), name: name, kind: kind, groupId: groupId, capturedAt: Library.timestamp())
            if keep(scan) { say(savedText(report)) }
        } catch {
            if (error as? ScanError)?.code != ScanError.cancelled.code { say(scanErrorText(error), error: true) }
        }
    }

    /// Resumes a scan set aside: what is scanned now adds to what was already scanned.
    func resume(_ id: String) async {
        guard let scan = library.scan(id), let draft = scan.draft, !scanning else { return }
        scanning = true
        notice = nil
        defer { scanning = false }
        do {
            let report = try await ScanLauncher.scan(draftId: draft.id)
            if keep(Library.resumed(scan, with: report)) { say(savedText(report)) }
        } catch {
            if (error as? ScanError)?.code != ScanError.cancelled.code { say(scanErrorText(error), error: true) }
        }
    }

    private func savedText(_ report: ScanReport) -> String {
        var text = L(report.status == .paused ? "library.savedPaused" : "library.saved")
        if report.skipped > 0 { text += " " + L("library.skipped", n: report.skipped) }
        return text
    }

    /// Keeps a scan set aside as it is: it becomes a finished scan (it can no longer be resumed).
    func keepAsIs(_ id: String) {
        guard let scan = library.scan(id), let draft = scan.draft else { return }
        // Its parts and the map of its place will not be used again.
        ScanLauncher.discardFiles(draft.id)
        keep(Library.keptAsIs(scan))
    }

    func rename(_ id: String, to name: String) {
        guard let scan = library.scan(id), let renamed = Library.renamed(scan, to: name) else { return }
        keep(renamed)
    }

    func remove(_ id: String) {
        guard let scan = library.scan(id) else { return }
        do {
            try store?.delete(id)
        } catch {
            say(error.localizedDescription, error: true)
            return
        }
        ScanLauncher.discardFiles(scan.draft?.id)
        ScanLauncher.discardFiles(scan.mapId)
        library.remove(id)
        if unsaved == id { unsaved = nil }
        refreshSummaries()
    }

    func move(_ id: String, to groupId: String?) {
        guard let scan = library.scan(id), let moved = library.moved(scan, to: groupId) else { return }
        keep(moved)
    }

    func retrySave() {
        guard let id = unsaved, let scan = library.scan(id) else { return }
        if keep(scan) { say(L("library.saved")) }
    }

    /// Adds a scan with its room, for trying the app without LiDAR (the demo rooms of the settings).
    func add(room: RoomData, name: String, kind: SceneKind) {
        let scan = RoomScan(id: Library.newId(), name: name, capturedAt: Library.timestamp(), kind: kind, room: room)
        if keep(scan) { say(L("library.saved")) }
    }

    /// Puts a scan in memory (first in the list), then writes it. False if the write failed: it stays in memory, to retry.
    @discardableResult
    private func keep(_ scan: RoomScan) -> Bool {
        library.put(scan)
        summaries[scan.id] = ScanSummary(scan)
        do {
            guard let store else { throw LibraryStore.StoreError.wouldNotReadBack }
            try store.save(scan)
            if unsaved == scan.id { unsaved = nil }
            return true
        } catch {
            unsaved = scan.id
            say("\(L("library.saveFailed")): \(error.localizedDescription)", error: true)
            return false
        }
    }

    // MARK: groups

    /// A new, empty group; gives its id, or nil if the name is empty or there are too many groups.
    @discardableResult
    func createGroup(named name: String) -> String? {
        let id = Library.newId()
        guard let groups = library.addingGroup(named: name, id: id, createdAt: Library.timestamp()), saveGroups(groups) else {
            return nil
        }
        return id
    }

    func renameGroup(_ id: String, to name: String) {
        guard let groups = library.renamingGroup(id, to: name) else { return }
        saveGroups(groups)
    }

    /// Deletes a group: its scans stay on this iPhone, without a group.
    func deleteGroup(_ id: String) {
        for scan in library.scans(in: id) {
            if let moved = library.moved(scan, to: nil) { keep(moved) }
        }
        saveGroups(library.groups.filter { $0.id != id })
    }

    @discardableResult
    private func saveGroups(_ groups: [ScanGroup]) -> Bool {
        do {
            guard let store else { throw LibraryStore.StoreError.wouldNotReadBack }
            try store.saveGroups(groups)
            library.setGroups(groups)
            return true
        } catch {
            say("\(L("library.saveFailed")): \(error.localizedDescription)", error: true)
            return false
        }
    }

    // MARK: exports

    /// The STL files of one scan, zipped, in a temporary folder: `<name>-stl.zip`.
    func stlArchive(of id: String) throws -> URL {
        guard let scan = library.scan(id) else { throw ExportError.nothingToExport }
        let files = roomStlFiles(analyzeRoom(scan.room, kind: scan.kind))
        guard !files.isEmpty else { throw ExportError.nothingToExport }
        return try write(zipStore(files, date: Date()), named: "\(exportName(scan.name))-stl.zip")
    }

    /// The STL files of a group (its rooms side by side, 1 m apart), zipped: `<group>-stl.zip`.
    func stlArchive(ofGroup groupId: String) throws -> URL {
        guard let group = library.group(groupId) else { throw ExportError.nothingToExport }
        let rooms = library.scans(in: groupId).reversed().map { (name: $0.name, analysis: analyzeRoom($0.room, kind: $0.kind)) }
        let files = groupStlFiles(Array(rooms))
        guard !files.isEmpty else { throw ExportError.nothingToExport }
        return try write(zipStore(files, date: Date()), named: "\(exportName(group.name))-stl.zip")
    }

    /// A group (or one scan) as a HomeSku place file, ready to import in HomeSku: `<name>.homesku.json`.
    func placeFile(ofGroup groupId: String) throws -> URL {
        guard let group = library.group(groupId) else { throw ExportError.nothingToExport }
        let scans = Array(library.scans(in: groupId).reversed())
        guard !scans.isEmpty else { throw ExportError.nothingToExport }
        return try write(placeFileData(name: group.name, scans: scans, exportedAt: Library.timestamp()), named: placeFileName(group.name))
    }

    func placeFile(of id: String) throws -> URL {
        guard let scan = library.scan(id) else { throw ExportError.nothingToExport }
        return try write(placeFileData(name: scan.name, scans: [scan], exportedAt: Library.timestamp()), named: placeFileName(scan.name))
    }

    enum ExportError: LocalizedError {
        case nothingToExport

        var errorDescription: String? { L("export.nothing") }
    }

    /// Each export in its own temporary folder, so two exports with the same name never overwrite each other.
    private func write(_ data: Data, named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Exports", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: helpers

    func say(_ text: String, error: Bool = false) {
        notice = Notice(text: text, isError: error)
    }

    private func refreshSummaries() {
        summaries = Dictionary(uniqueKeysWithValues: library.scans.map { ($0.id, ScanSummary($0)) })
    }

    static func dateText(_ iso: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = parser.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return iso }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    static func areaText(_ area: Double) -> String {
        "\(area.formatted(.number.precision(.fractionLength(0...1)))) m²"
    }

    static func lengthText(_ metres: Double) -> String {
        "\(metres.formatted(.number.precision(.fractionLength(2)))) m"
    }
}
