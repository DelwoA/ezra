import SwiftUI

/// Always the dark colours: the Dynamic Island is black, and the Lock Screen card should look the same.
enum LiveActivityTheme {
    static let panel = color(Palette.panel)
    static let card = color(Palette.card)
    static let text = color(Palette.text)
    static let muted = color(Palette.muted)
    static let accent = color(Palette.accent)
    static let accentSoft = accent.opacity(Palette.softOpacity)
    /// While a dictation is recorded.
    static let glow = color(Palette.accentGlow)
    static let glowSoft = glow.opacity(0.22)
    static let stop = color(Palette.destructive)
    static let stopSoft = stop.opacity(0.18)

    private static func color(_ shade: Palette.Shade) -> Color {
        let (red, green, blue) = Palette.Shade.components(of: shade.dark)
        return Color(red: red, green: green, blue: blue)
    }
}
