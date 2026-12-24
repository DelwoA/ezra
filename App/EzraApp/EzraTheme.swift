import EzraIPC
import SwiftUI

/// The app's colours. The values are in `Palette`, which the keyboard and the Live Activity share.
enum EzraTheme {
    static let page = Color(Palette.page)
    static let card = Color(Palette.card)
    static let raised = Color(Palette.raised)
    static let hairline = Color(Palette.hairline)
    /// A field inside a card.
    static let well = Color(uiColor: UIColor(.init(dark: Palette.panel.dark, light: Palette.page.light)))

    /// In the small pictures of the keyboard, as on the keyboard itself.
    static let key = Color(uiColor: UIColor(.init(dark: Palette.raised.dark, light: Palette.card.light)))

    static let text = Color(Palette.text)
    static let secondary = Color(Palette.secondary)
    static let muted = Color(Palette.muted)

    static let accent = Color(Palette.accent)
    static let accentPressed = Color(Palette.accentPressed)
    static let onAccent = Color(Palette.onAccent)

    static let destructive = Color(Palette.destructive)

    /// The empty part of a progress ring, a dot still to come, and a switch that is off.
    static let track = Color(uiColor: UIColor(.init(dark: Palette.popup.dark, light: Palette.tray.light)))
    /// Above a card, such as an alert in the moving picture of Settings.
    static let popup = Color(Palette.popup)
}

/// What a badge, a note or a banner means.
enum Tone {
    case accent
    case success
    case warning
    case error
    case neutral

    private var shade: Palette.Shade {
        switch self {
        case .accent: Palette.accent
        case .success: Palette.success
        case .warning: Palette.warning
        case .error: Palette.destructive
        case .neutral: Palette.neutral
        }
    }
    var color: Color { Color(shade) }
    var soft: Color { Color(uiColor: UIColor(soft: shade)) }
}

extension Color {
    fileprivate init(_ shade: Palette.Shade) { self.init(uiColor: UIColor(shade)) }
}

extension KeyboardOptions.Appearance {
    /// Nil follows the phone.
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .system: nil
        case .light: .light
        }
    }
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

    /// Ends a page above the floating tab bar, which would otherwise cover whatever scrolls below it. The last
    /// 16 points fade out, and the page can scroll that much further than the bar.
    func endsAboveTabBar(_ isOn: Bool = true) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isOn {
                EzraTheme.page
                    .mask {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                .frame(height: 16)
                            Color.black
                        }
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .frame(height: 16)
                    .accessibilityHidden(true)
            }
        }
    }

    /// A group of things that belong together, on a page of cards.
    func card(_ tone: Tone? = nil, verticalPadding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        return
            padding(.horizontal, 16)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone?.soft ?? EzraTheme.card, in: shape)
            .overlay { shape.strokeBorder(tone?.color.opacity(0.35) ?? EzraTheme.hairline) }
    }
}

/// A short fact in a capsule.
struct Badge: View {
    let title: Text
    var symbol: String?
    /// Nil for a plain fact.
    var tone: Tone?

    init(_ title: LocalizedStringKey, _ symbol: String? = nil, tone: Tone? = nil) {
        self.init(Text(title), symbol, tone: tone)
    }

    init(_ title: Text, _ symbol: String? = nil, tone: Tone? = nil) {
        self.title = title
        self.symbol = symbol
        self.tone = tone
    }

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            title
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tone?.color ?? EzraTheme.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tone?.soft ?? EzraTheme.raised, in: .capsule)
    }
}

/// The main action of a card or page.
struct AccentButtonStyle: ButtonStyle {
    /// Fills the width of the card or page.
    var isWide = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(isWide ? .body.weight(.semibold) : .subheadline.weight(.semibold))
            .foregroundStyle(EzraTheme.onAccent)
            .padding(.horizontal, 16)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: isWide ? 54 : 36)
            .background(
                configuration.isPressed ? EzraTheme.accentPressed : EzraTheme.accent,
                in: .rect(cornerRadius: isWide ? 16 : 18)
            )
            // The colour is a little lower than what a finger needs.
            .frame(minHeight: 44)
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(isWide && configuration.isPressed && !reducesMotion ? 0.98 : 1)
            .animation(.easeOut(duration: 0.2), value: configuration.isPressed)
    }
}

/// Every other action.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(configuration.role == .destructive ? EzraTheme.destructive : EzraTheme.text)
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
    static var wideAccent: AccentButtonStyle { .init(isWide: true) }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { .init() }
}
