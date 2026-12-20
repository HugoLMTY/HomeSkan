import UIKit

extension ScanAppearance {
    /// The keys of the scan screen's texts (`scanner.<key>` in Localizable.strings). Texts with `{n}` or `{type}` keep them:
    /// the screen fills them in.
    static let textKeys = [
        "cancel", "done", "pause", "resume", "saveLater", "locating", "looking", "finishAsIs", "scanToUpdate", "part",
        "pausedOne", "pausedMany", "pausing", "building", "saving", "useScan", "discardTitle", "discardAll", "discardVisit",
        "keepScanning", "discard", "saveFailedTitle", "ok", "nothingToSave", "tag", "tagCount", "tagMenu", "tagHint",
        "tagOtherEnd", "tagCancel", "tagUndo", "tagMissed", "tagRemoved", "tagFirstEnd", "tagged", "torchTurnOn",
        "torchTurnOff", "torchUnavailable",
    ]

    /// The scan screen in the app's language and colours.
    static func app() -> ScanAppearance {
        var strings: [String: Any] = [:]
        for key in textKeys { strings[key] = L("scanner.\(key)") }
        for kind in TagKind.all { strings["tag.\(kind.id)"] = L("tag.\(kind.id)") }
        let theme: [String: Any] = ["primary": Theme.primaryComponents, "primaryForeground": Theme.onPrimaryComponents]
        return ScanAppearance(strings: strings, theme: theme)
    }
}
