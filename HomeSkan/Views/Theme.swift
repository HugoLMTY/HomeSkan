import SwiftUI

/// The app's colours: always dark, the same as HomeSku's (its Anubis tokens, `-dark` values). HomeSku's blue is the colour of actions.
enum Theme {
    static let background = Color(hex: 0x090B0C)
    static let card = Color(hex: 0x15181A)
    static let muted = Color(hex: 0x1E2325)
    static let foreground = Color(hex: 0xECEEF0)
    static let secondary = Color(hex: 0xABB5BB)
    static let primary = Color(hex: 0x8FB4FF)
    static let onPrimary = Color(hex: 0x0A1730)
    static let online = Color(hex: 0x00F4C4)
    static let warning = Color(hex: 0xF0965E)
    static let destructive = Color(hex: 0xF1565C)

    /// The same two colours for the scan screen (UIKit), as [r, g, b, a] between 0 and 1.
    static let primaryComponents: [Double] = components(0x8FB4FF)
    static let onPrimaryComponents: [Double] = components(0x0A1730)

    private static func components(_ hex: UInt32) -> [Double] {
        [Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255, 1]
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// A text of Localizable.strings.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// A text with a number: `key.one` for 1, `key.other` otherwise (like HomeSku's two-form texts), `{n}` replaced by the number.
func L(_ key: String, n: Int) -> String {
    NSLocalizedString(n == 1 ? "\(key).one" : "\(key).other", comment: "").replacingOccurrences(of: "{n}", with: String(n))
}

/// A text with named values: `{name}` replaced by `values["name"]`.
func L(_ key: String, _ values: [String: String]) -> String {
    values.reduce(L(key)) { text, pair in text.replacingOccurrences(of: "{\(pair.key)}", with: pair.value) }
}
