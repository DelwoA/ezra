import SwiftUI

/// Always the dark colours: the Dynamic Island is black, and the Lock Screen card should look the same.
enum LiveActivityTheme {
    static let page = color(Palette.page)
    static let raised = color(Palette.raised)
    static let text = color(Palette.text)
    static let muted = color(Palette.muted)
    static let accent = color(Palette.accent)
    static let accentSoft = accent.opacity(Palette.softOpacity)
    static let onAccent = color(Palette.onAccent)

    private static func color(_ shade: Palette.Shade) -> Color {
        let (red, green, blue) = Palette.Shade.components(of: shade.dark)
        return Color(red: red, green: green, blue: blue)
    }
}
