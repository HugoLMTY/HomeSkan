import SwiftUI

/// The tile of an icon at the start of a row, as in iOS Settings: the main colour behind, the ink on top.
struct IconTile: View {
    let systemName: String
    var fill: Color = Theme.primary
    var ink: Color = Theme.onPrimary

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: 30, height: 30)
            .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// A small label next to a scan's name ("Paused").
struct ChipLabel: View {
    let text: String
    var warning = false

    var body: some View {
        let tone = warning ? Theme.warning : Theme.secondary
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .foregroundStyle(tone)
            .background(tone.opacity(0.16), in: Capsule())
    }
}

/// **The scan button**: the main action of the app, large and in the main colour, full width. Grey while scanning is not
/// possible (no LiDAR, a scan already open).
struct ScanButton: View {
    let title: String
    let scanning: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if scanning {
                    ProgressView().tint(Theme.onPrimary)
                } else {
                    Image(systemName: "viewfinder").font(.title3.weight(.semibold))
                }
                Text(title).font(.headline)
            }
            .foregroundStyle(Theme.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .tint(Theme.primary)
        .disabled(!enabled)
    }
}

/// The bar at the bottom of a screen, on iOS's blurred background above the list that scrolls under it. The scan button
/// lives there, within thumb's reach.
struct BottomBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 10) { content }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
    }
}

extension View {
    /// Grouped lists on the app's background, rows on the card colour. No tint on the list itself: long-press menus, alerts and
    /// action sheets keep iOS's colours; the main colour goes to the sections that need it (`appTint`).
    func appList() -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
    }

    func appTint() -> some View {
        tint(Theme.primary)
    }

    func appRow() -> some View {
        listRowBackground(Theme.card)
    }
}

/// iOS's share sheet for files made by the app (a .zip of STL files, a place file for HomeSku).
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
