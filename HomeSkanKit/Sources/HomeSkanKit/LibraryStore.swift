import Foundation

/// The library on disk, in the app's Application Support folder, laid out like HomeSku's Capacitor app did:
/// `Scans/<id>.json` (one file per scan, so a damaged file loses one scan, not all) and `ScanGroups.json`.
/// Every file is written in one go (`.atomic`) and read back before it is written: what would not read is not written.
public struct LibraryStore: Sendable {
    public enum StoreError: Error, Equatable {
        case invalidId
        case wouldNotReadBack
    }

    /// What the disk held: the scans that read, and how many files did not (they are left out, but said, not hidden).
    public struct Read: Sendable {
        public var library: Library
        public var unreadable: Int
        /// Why the first unreadable file was left out (in English, as the error says).
        public var reason: String?
    }

    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// The store of the app: Application Support. Scans are small (tens of KB) and stay in the iPhone's backups.
    public static func applicationSupport() throws -> LibraryStore {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return LibraryStore(folder: base)
    }

    private var scansFolder: URL { folder.appendingPathComponent("Scans", isDirectory: true) }
    private var groupsFile: URL { folder.appendingPathComponent("ScanGroups.json") }

    private func file(for id: String) throws -> URL {
        guard Library.isLibraryId(id) else { throw StoreError.invalidId }
        return scansFolder.appendingPathComponent("\(id).json")
    }

    public func read() -> Read {
        var scans: [RoomScan] = []
        var unreadable = 0
        var reason: String?
        var seen = Set<String>()
        let files = (try? FileManager.default.contentsOfDirectory(at: scansFolder, includingPropertiesForKeys: nil)) ?? []
        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "json" {
            do {
                let scan = try JSONDecoder().decode(RoomScan.self, from: Data(contentsOf: url))
                guard !seen.contains(scan.id) else { continue }
                seen.insert(scan.id)
                scans.append(scan)
            } catch {
                unreadable += 1
                if reason == nil { reason = Self.describe(error) }
            }
        }
        let groups = (try? Data(contentsOf: groupsFile)).map(Library.parseGroups) ?? []
        return Read(library: Library(scans: scans, groups: groups), unreadable: unreadable, reason: reason)
    }

    public func save(_ scan: RoomScan) throws {
        let data = try JSONEncoder().encode(scan)
        guard (try? JSONDecoder().decode(RoomScan.self, from: data)) != nil else { throw StoreError.wouldNotReadBack }
        try FileManager.default.createDirectory(at: scansFolder, withIntermediateDirectories: true)
        try data.write(to: try file(for: scan.id), options: .atomic)
    }

    public func delete(_ id: String) throws {
        let url = try file(for: id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    public func saveGroups(_ groups: [ScanGroup]) throws {
        let data = try JSONEncoder().encode(groups)
        guard Library.parseGroups(data).count == groups.count else { throw StoreError.wouldNotReadBack }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: groupsFile, options: .atomic)
    }

    /// A short reason for a file that did not read.
    static func describe(_ error: Error) -> String {
        switch error {
        case DecodingError.dataCorrupted(let context): return context.debugDescription
        case DecodingError.keyNotFound(let key, _): return "\"\(key.stringValue)\" is missing."
        case DecodingError.typeMismatch(_, let context): return context.debugDescription
        case DecodingError.valueNotFound(_, let context): return context.debugDescription
        default: return error.localizedDescription
        }
    }
}
