import HomeSkanKit
import SwiftUI

/// One scan: the room in 3D, what HomeSkan reads of it (area, ceiling, walls, furniture), and its exports.
struct ScanDetailView: View {
    @ObservedObject var model: LibraryModel
    let scanId: String

    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""
    @State private var deleting = false
    @State private var sharing: SharedFiles?
    @State private var exportFailure: String?

    var body: some View {
        if let scan = model.library.scan(scanId) {
            content(scan, analysis: analyzeRoom(scan.room, kind: scan.kind))
        } else {
            // Deleted while open.
            Text(L("scan.gone")).foregroundStyle(Theme.secondary)
        }
    }

    private func content(_ scan: RoomScan, analysis: RoomAnalysis) -> some View {
        List {
            Section {
                RoomPreview(analysis: analysis)
                    .frame(height: 280)
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text(L("preview.hint"))
            }

            if let draft = scan.draft {
                Section {
                    Text(L("scan.pausedHint")).font(.footnote).foregroundStyle(Theme.secondary)
                    HStack(spacing: 12) {
                        if draft.resumable {
                            Button(L("scan.continue")) { Task { await model.resume(scan.id) } }
                                .buttonStyle(.borderedProminent)
                                .disabled(!model.canScan || model.scanning)
                        }
                        Button(L("scan.keepAsIs")) { model.keepAsIs(scan.id) }
                            .buttonStyle(.bordered)
                    }
                }
                .appRow()
                .appTint()
            }

            Section(L("detail.measures")) {
                if analysis.empty {
                    Text(L("detail.empty")).foregroundStyle(Theme.secondary)
                } else {
                    fact(scan.kind == .outdoor ? L("detail.groundArea") : L("detail.floorArea"), LibraryModel.areaText(analysis.floorArea))
                    fact(L("detail.size"), "\(LibraryModel.lengthText(analysis.length)) × \(LibraryModel.lengthText(analysis.width))")
                    if scan.kind == .indoor {
                        fact(L("detail.perimeter"), LibraryModel.lengthText(analysis.perimeter))
                        fact(L("detail.ceiling"), LibraryModel.lengthText(analysis.ceilingHeight))
                        fact(L("detail.volume"), "\(analysis.volume.formatted(.number.precision(.fractionLength(1)))) m³")
                        fact(L("detail.shape"), L("shape.\(analysis.shape.rawValue)"))
                    }
                    if analysis.furnitureArea > 0 {
                        fact(L("detail.occupancy"), (analysis.occupancy).formatted(.percent.precision(.fractionLength(0))))
                    }
                }
            }
            .appRow()

            if !analysis.walls.isEmpty {
                Section(L("detail.walls")) {
                    ForEach(analysis.walls, id: \.id) { wall in
                        let openings = analysis.openings.filter { $0.wall == wall.id }
                        fact(L("detail.wall", ["letter": wall.letter]), LibraryModel.lengthText(wall.length),
                             detail: openings.isEmpty ? nil : openingsText(openings))
                    }
                }
                .appRow()
            }

            if !analysis.inventory.isEmpty {
                Section(L("detail.furniture")) {
                    ForEach(analysis.inventory, id: \.category) { line in
                        fact(categoryText(line.category), "\(line.count)")
                    }
                }
                .appRow()
            }

            if !analysis.warnings.isEmpty {
                Section {
                    ForEach(analysis.warnings, id: \.code) { warning in
                        Label(L("warning.\(warning.code.rawValue)", ["n": String(warning.count ?? 0)]), systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                    }
                }
                .appRow()
            }

            Section {
                Button { export { try model.stlArchive(of: scan.id) } } label: {
                    Label(L("export.stl"), systemImage: "cube")
                }
                Button { export { try model.placeFile(of: scan.id) } } label: {
                    Label(L("export.homesku"), systemImage: "house")
                }
            } header: {
                Text(L("export.title"))
            } footer: {
                Text(L("export.hint"))
            }
            .appRow()
            .appTint()
        }
        .appList()
        .navigationTitle(scan.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { newName = scan.name; renaming = true } label: { Label(L("common.rename"), systemImage: "pencil") }
                    Menu {
                        Button(L("group.none")) { model.move(scan.id, to: nil) }
                        ForEach(model.library.groups) { group in
                            Button(group.name) { model.move(scan.id, to: group.id) }.disabled(scan.groupId == group.id)
                        }
                    } label: {
                        Label(L("group.move"), systemImage: "folder")
                    }
                    Button(role: .destructive) { deleting = true } label: { Label(L("common.delete"), systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .alert(L("scan.renameTitle"), isPresented: $renaming) {
            TextField(L("scan.name"), text: $newName)
            Button(L("common.cancel"), role: .cancel) {}
            Button(L("common.rename")) { model.rename(scan.id, to: newName) }
        }
        .confirmationDialog(L("scan.deleteTitle", ["name": scan.name]), isPresented: $deleting, titleVisibility: .visible) {
            Button(L("common.delete"), role: .destructive) {
                model.remove(scan.id)
                dismiss()
            }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(L("scan.deleteHint"))
        }
        .sheet(item: $sharing) { shared in ShareSheet(urls: shared.urls).ignoresSafeArea() }
        .alert(L("export.failed"), isPresented: Binding(get: { exportFailure != nil }, set: { if !$0 { exportFailure = nil } })) {
            Button(L("common.ok"), role: .cancel) {}
        } message: {
            Text(exportFailure ?? "")
        }
    }

    private func fact(_ label: String, _ value: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(Theme.foreground)
                if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.secondary) }
            }
            Spacer()
            Text(value).foregroundStyle(Theme.secondary).monospacedDigit()
        }
    }

    /// "1 door, 2 windows".
    private func openingsText(_ openings: [PlanOpening]) -> String {
        [OpeningKind.door, .window, .opening].compactMap { kind in
            let n = openings.filter { $0.kind == kind }.count
            return n > 0 ? L("opening.\(kind.rawValue)", n: n) : nil
        }.joined(separator: ", ")
    }

    /// A RoomPlan category in the app's language; an unknown one (a newer iOS) stays as RoomPlan names it.
    private func categoryText(_ category: String) -> String {
        let key = "category.\(category)"
        let text = L(key)
        return text == key ? category : text
    }

    private func export(_ make: () throws -> URL) {
        do {
            sharing = SharedFiles(urls: [try make()])
        } catch {
            exportFailure = error.localizedDescription
        }
    }
}
