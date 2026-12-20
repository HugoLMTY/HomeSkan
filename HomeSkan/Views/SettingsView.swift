import HomeSkanKit
import SwiftUI

/// Settings: the language (iOS's own setting for the app), demo rooms to try the app without LiDAR, and the version.
struct SettingsView: View {
    @ObservedObject var model: LibraryModel

    /// The app's version, as in iOS Settings: "1.0 (12)".
    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Label(L("settings.language"), systemImage: "globe")
                }
            } footer: {
                Text(L("settings.languageHint"))
            }
            .appRow()

            Section {
                ForEach(DemoRoom.all) { demo in
                    Button {
                        model.add(room: demo.room, name: demo.name, kind: demo.kind)
                    } label: {
                        Label(demo.name, systemImage: demo.kind == .outdoor ? "tree" : "door.left.hand.open")
                    }
                }
            } header: {
                Text(L("settings.demo"))
            } footer: {
                Text(L("settings.demoHint"))
            }
            .appRow()

            Section {
            } footer: {
                VStack(spacing: 4) {
                    Text("HomeSkan \(appVersion)")
                    Text(L("settings.about"))
                }
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            }
        }
        .appList()
        .appTint()
        .navigationTitle(L("settings.title"))
    }
}

/// HomeSku's demo rooms, bundled with the app (Resources/DemoRooms.json).
struct DemoRoom: Identifiable, Decodable {
    let id: String
    let kind: SceneKind
    let names: [String: String]
    let room: RoomData

    enum CodingKeys: String, CodingKey { case id, kind, names = "name", room }

    var name: String {
        let french = Locale.preferredLanguages.first?.hasPrefix("fr") == true || Bundle.main.preferredLocalizations.first == "fr"
        return names[french ? "fr" : "en"] ?? id
    }

    static let all: [DemoRoom] = {
        guard let url = Bundle.main.url(forResource: "DemoRooms", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([DemoRoom].self, from: data)) ?? []
    }()
}
