import HomeSkanKit
import SwiftUI

/// The home screen: the scans kept on this iPhone, one section per group (even empty: a group is made before scanning into it),
/// then the scans in no group. At the bottom, indoor or outdoor, the group to keep the next scan in, and the big scan button.
struct LibraryView: View {
    @ObservedObject var model: LibraryModel

    @State private var kind: SceneKind = .indoor
    /// The group to keep the next scan in (empty: no group).
    @State private var target = ""
    @State private var renaming: RoomScan?
    @State private var newName = ""
    @State private var deleting: RoomScan?
    @State private var creatingGroup = false
    @State private var groupDraft = ""
    @State private var renamingGroup: ScanGroup?
    @State private var deletingGroup: ScanGroup?
    @State private var sharing: SharedFiles?
    @State private var exportFailure: String?

    private var library: Library { model.library }

    /// The chosen group if it still exists (a deleted group brings back "No group").
    private var targetGroup: ScanGroup? { library.group(target) }

    var body: some View {
        List {
            if let notice = model.notice {
                Section {
                    HStack {
                        Text(notice.text)
                            .font(.footnote)
                            .foregroundStyle(notice.isError ? Theme.destructive : Theme.secondary)
                        Spacer()
                        if model.unsaved != nil {
                            Button(L("library.retry")) { model.retrySave() }.buttonStyle(.bordered)
                        }
                    }
                    .appRow()
                }
                .appTint()
            }

            ForEach(library.groups) { group in
                Section {
                    let inGroup = library.scans(in: group.id)
                    if inGroup.isEmpty {
                        Text(L("group.empty")).font(.footnote).foregroundStyle(Theme.secondary).appRow()
                    }
                    ForEach(inGroup) { scan in scanRow(scan) }
                } header: {
                    groupHeader(group)
                }
            }

            let loose = library.scans(in: nil)
            if !loose.isEmpty || library.groups.isEmpty {
                Section {
                    if loose.isEmpty && model.loaded {
                        Text(L("library.none")).foregroundStyle(Theme.secondary).appRow()
                    }
                    ForEach(loose) { scan in scanRow(scan) }
                } header: {
                    Text(library.groups.isEmpty ? L("library.scans") : L("group.none"))
                } footer: {
                    if let unreadable = model.unreadable {
                        Text(L("library.unreadable", n: unreadable.count)).foregroundStyle(Theme.warning)
                    }
                }
            }
        }
        .appList()
        .navigationTitle("HomeSkan")
        .navigationDestination(for: String.self) { id in ScanDetailView(model: model, scanId: id) }
        .safeAreaInset(edge: .bottom) { scanBar }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink { SettingsView(model: model) } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel(L("settings.title"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { groupDraft = ""; creatingGroup = true } label: { Image(systemName: "folder.badge.plus") }
                    .accessibilityLabel(L("group.new"))
            }
        }
        .alert(L("group.new"), isPresented: $creatingGroup) {
            TextField(L("group.name"), text: $groupDraft)
            Button(L("common.cancel"), role: .cancel) {}
            Button(L("group.create")) {
                if let id = model.createGroup(named: groupDraft) { target = id }
            }
        }
        .alert(L("group.rename"), isPresented: Binding(get: { renamingGroup != nil }, set: { if !$0 { renamingGroup = nil } })) {
            TextField(L("group.name"), text: $groupDraft)
            Button(L("common.cancel"), role: .cancel) { renamingGroup = nil }
            Button(L("common.rename")) {
                if let group = renamingGroup { model.renameGroup(group.id, to: groupDraft) }
                renamingGroup = nil
            }
        }
        .confirmationDialog(
            deletingGroup?.name ?? "",
            isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
            titleVisibility: .visible
        ) {
            Button(L("group.delete"), role: .destructive) {
                if let group = deletingGroup { model.deleteGroup(group.id) }
                deletingGroup = nil
            }
            Button(L("common.cancel"), role: .cancel) { deletingGroup = nil }
        } message: {
            Text(L("group.deleteHint"))
        }
        .alert(L("scan.renameTitle"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(L("scan.name"), text: $newName)
            Button(L("common.cancel"), role: .cancel) { renaming = nil }
            Button(L("common.rename")) {
                if let scan = renaming { model.rename(scan.id, to: newName) }
                renaming = nil
            }
        }
        .confirmationDialog(
            L("scan.deleteTitle", ["name": deleting?.name ?? ""]),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button(L("common.delete"), role: .destructive) {
                if let scan = deleting { model.remove(scan.id) }
                deleting = nil
            }
            Button(L("common.cancel"), role: .cancel) { deleting = nil }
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

    private func groupHeader(_ group: ScanGroup) -> some View {
        HStack {
            Text(group.name)
            Spacer()
            Menu {
                Button { export { try model.stlArchive(ofGroup: group.id) } } label: {
                    Label(L("export.stlGroup"), systemImage: "cube")
                }
                Button { export { try model.placeFile(ofGroup: group.id) } } label: {
                    Label(L("export.homeskuGroup"), systemImage: "house")
                }
                Divider()
                Button { groupDraft = group.name; renamingGroup = group } label: { Label(L("group.rename"), systemImage: "pencil") }
                Button(role: .destructive) { deletingGroup = group } label: { Label(L("group.delete"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.body)
            }
            .tint(Theme.secondary)
            .accessibilityLabel(L("group.actions"))
        }
    }

    /// A scan: tap to open it, swipe left to rename or delete it, long press to also move it to a group or export it.
    private func scanRow(_ scan: RoomScan) -> some View {
        NavigationLink(value: scan.id) {
            ScanRowView(scan: scan, facts: model.facts(scan))
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { deleting = scan } label: { Label(L("common.delete"), systemImage: "trash") }
            Button { newName = scan.name; renaming = scan } label: { Label(L("common.rename"), systemImage: "pencil") }
                .tint(Theme.secondary)
        }
        .contextMenu {
            if let draft = scan.draft {
                if draft.resumable {
                    Button { Task { await model.resume(scan.id) } } label: { Label(L("scan.continue"), systemImage: "viewfinder") }
                        .disabled(!model.canScan || model.scanning)
                }
                Button { model.keepAsIs(scan.id) } label: { Label(L("scan.keepAsIs"), systemImage: "checkmark.circle") }
                Divider()
            }
            Menu {
                Button(L("group.none")) { model.move(scan.id, to: nil) }
                    .disabled(scan.groupId == nil || library.group(scan.groupId ?? "") == nil)
                ForEach(library.groups) { group in
                    Button(group.name) { model.move(scan.id, to: group.id) }
                        .disabled(scan.groupId == group.id)
                }
            } label: {
                Label(L("group.move"), systemImage: "folder")
            }
            Button { export { try model.stlArchive(of: scan.id) } } label: { Label(L("export.stl"), systemImage: "cube") }
            Button { newName = scan.name; renaming = scan } label: { Label(L("common.rename"), systemImage: "pencil") }
            Button(role: .destructive) { deleting = scan } label: { Label(L("common.delete"), systemImage: "trash") }
        }
        .appRow()
    }

    private func export(_ make: () throws -> URL) {
        do {
            sharing = SharedFiles(urls: [try make()])
        } catch {
            exportFailure = error.localizedDescription
        }
    }

    /// The scan bar, at the bottom: indoor or outdoor and the group, then the big button; the LiDAR's state under it if it is missing.
    private var scanBar: some View {
        BottomBar {
            HStack(spacing: 10) {
                Picker(L("scan.kind"), selection: $kind) {
                    Text(L("kind.indoor")).tag(SceneKind.indoor)
                    Text(L("kind.outdoor")).tag(SceneKind.outdoor)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Menu {
                    Picker(L("group.into"), selection: $target) {
                        Text(L("group.none")).tag("")
                        ForEach(library.groups) { group in Text(group.name).tag(group.id) }
                    }
                    Divider()
                    Button { groupDraft = ""; creatingGroup = true } label: { Label(L("group.new"), systemImage: "folder.badge.plus") }
                } label: {
                    // Explicit colours: a menu's label otherwise takes the system tint (blue).
                    HStack(spacing: 6) {
                        Image(systemName: "folder").foregroundStyle(Theme.primary)
                        Text(targetGroup?.name ?? L("group.none")).foregroundStyle(Theme.foreground).lineLimit(1)
                    }
                    .font(.subheadline)
                    .frame(maxWidth: 140, alignment: .trailing)
                }
            }

            ScanButton(
                title: kind == .outdoor ? L("scan.outdoor") : L("scan.indoor"),
                scanning: model.scanning,
                enabled: model.canScan && !model.scanning
            ) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await model.capture(kind: kind, groupId: targetGroup?.id) }
            }

            if !model.canScan {
                HStack(spacing: 6) {
                    Circle().fill(Theme.warning).frame(width: 7, height: 7)
                    Text(L("lidar.none"))
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            }
        }
    }
}

/// Files to hand to the share sheet.
struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// A kept scan: its icon, name and chips, and what it holds. A paused scan says so.
struct ScanRowView: View {
    let scan: RoomScan
    let facts: String

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: scan.kind == .outdoor ? "tree" : "door.left.hand.open", fill: Theme.muted, ink: Theme.foreground)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(scan.name).lineLimit(1).foregroundStyle(Theme.foreground)
                    if scan.draft != nil { ChipLabel(text: L("scan.paused"), warning: true) }
                }
                Text(facts).font(.footnote).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
