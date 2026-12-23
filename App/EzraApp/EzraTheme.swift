import SwiftUI

/// The app's colours. The values are in `Palette`, which the keyboard and the Live Activity share.
enum EzraTheme {
    static let page = Color(Palette.page)
    static let card = Color(Palette.card)
    static let raised = Color(Palette.raised)
    static let hairline = Color(Palette.hairline)

    static let text = Color(Palette.text)
    static let secondary = Color(Palette.secondary)
    static let muted = Color(Palette.muted)

    static let accent = Color(Palette.accent)
    static let accentPressed = Color(Palette.accentPressed)
    static let accentHighlight = Color(Palette.accentHighlight)
    static let accentSoft = Color(uiColor: UIColor(Palette.accent, opacity: Palette.softOpacity))
    static let onAccent = Color(Palette.onAccent)
}

extension Color {
    fileprivate init(_ shade: Palette.Shade) { self.init(uiColor: UIColor(shade)) }
}

extension View {
    /// The page behind a list or form, instead of the system's grey.
    func themedPage() -> some View {
        scrollContentBackground(.hidden).background(EzraTheme.page)
    }

    /// The explanation below a section.
    func themedFooter() -> some View {
        foregroundStyle(EzraTheme.muted)
    }

    func themedRows() -> some View {
        listRowBackground(EzraTheme.card).listRowSeparatorTint(EzraTheme.hairline)
    }
}

/// The main action of a card.
struct AccentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(EzraTheme.onAccent)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(configuration.isPressed ? EzraTheme.accentPressed : EzraTheme.accent, in: .capsule)
            // The colour is a little lower than what a finger needs.
            .frame(minHeight: 44)
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.5)
    }
}

/// Every other action.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(configuration.role == .destructive ? Color.red : EzraTheme.text)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(EzraTheme.raised, in: .capsule)
            .overlay { Capsule().strokeBorder(EzraTheme.hairline) }
            .frame(minHeight: 44)
            .contentShape(.rect)
            .opacity(isEnabled && !configuration.isPressed ? 1 : 0.5)
    }
}

extension ButtonStyle where Self == AccentButtonStyle {
    static var accent: AccentButtonStyle { .init() }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { .init() }
}
