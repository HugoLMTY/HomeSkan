import UIKit

/// Texts and colours of the scan screen. The app passes them for each scan (from its own Localizable.strings and theme):
/// the interface language and theme live in the app, the screen itself only keeps defaults
/// (English, cyan) for when none are passed.
struct ScanAppearance {
    var strings: [String: String] = [:]
    /// Background of the primary button, and the colour of its text.
    var primary = UIColor(red: 0.247, green: 0.812, blue: 0.847, alpha: 1)
    var primaryForeground = UIColor(red: 0.039, green: 0.082, blue: 0.125, alpha: 1)

    init() {}

    /// `strings`: key → text; `theme`: `primary` and `primaryForeground` as `[r, g, b, a]` between 0 and 1.
    init(strings: [String: Any]?, theme: [String: Any]?) {
        self.strings = (strings ?? [:]).compactMapValues { $0 as? String }
        if let color = ScanAppearance.color(theme?["primary"]) { primary = color }
        if let color = ScanAppearance.color(theme?["primaryForeground"]) { primaryForeground = color }
    }

    func text(_ key: String, _ fallback: String) -> String {
        strings[key] ?? fallback
    }

    /// The text with `{n}` replaced by `n`.
    func text(_ key: String, _ fallback: String, n: Int) -> String {
        text(key, fallback).replacingOccurrences(of: "{n}", with: String(n))
    }

    private static func color(_ value: Any?) -> UIColor? {
        guard let components = (value as? [Any])?.compactMap({ ($0 as? NSNumber)?.doubleValue }), components.count == 4 else {
            return nil
        }
        return UIColor(red: components[0], green: components[1], blue: components[2], alpha: components[3])
    }
}
