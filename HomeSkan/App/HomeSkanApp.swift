import SwiftUI

/// HomeSkan: scan rooms with the iPhone's LiDAR, keep them in groups, export them as STL files or as a home for HomeSku.
/// Everything stays on the iPhone; nothing needs a server.
@main
struct HomeSkanApp: App {
    @StateObject private var model = LibraryModel()
    /// The scans opened on top of the library (by id).
    @State private var path: [String] = []

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                LibraryView(model: model)
            }
            .onAppear {
                model.load()
                #if DEBUG
                // `-openScan <id>` at launch opens that scan: for screenshots taken from the command line (simulator).
                if let id = UserDefaults.standard.string(forKey: "openScan"), model.library.scan(id) != nil { path = [id] }
                #endif
            }
            .preferredColorScheme(.dark)
        }
    }
}
