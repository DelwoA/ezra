import EzraIPC
import EzraSetup
import SwiftUI

/// Switches the clipboard history on and off, clears it, and says how the copies look and how long they stay.
///
/// What the history keeps stands above the switch, because copies can hold passwords. The page shows no copies and
/// does not say how many there are: the app never opens them.
struct ClipboardSettingsView: View {
    let services: AppServices
    @State private var asksToTurnOff = false
    @State private var asksToClear = false
    /// A shorter time that the user has chosen and not confirmed yet.
    @State private var shorterLifetime: ClipboardOptions.Lifetime?
    /// Only until the user leaves the page or the app, because the keyboard may add the next copy then.
    @State private var hasCleared = false
    @Environment(\.scenePhase) private var scenePhase

    private var isOn: Bool { services.settings.clipboard?.isOn == true }
    private var lifetime: ClipboardOptions.Lifetime { services.settings.clipboard?.lifetime ?? .day }
    private var reachesKeyboard: Bool { services.keyboard.presence != .noSharedFolder }

    var body: some View {
        Form {
            explanation
            history
            if isOn {
                look
                time
                clear
            }
            stopAsking
        }
        .endsAboveTabBar()
        .themedPage()
        .navigationTitle("Clipboard")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { hasCleared = false }
        .onDisappear { hasCleared = false }
        .onChange(of: services.isClipboardUnfinished) { _, isUnfinished in
            if isUnfinished { announce(problem) }
        }
    }

    // MARK: What it keeps

    @ViewBuilder private var explanation: some View {
        Section("What it keeps") {
            Text(
                "Each time you open the clipboard in the keyboard, \(services.identity.displayName) adds the last text, link or picture you copied, so that you can use it again with a tap. This includes what you copied on your other Apple devices nearby. Files, videos and pictures above 5 MB are not kept."
            )
            .font(.subheadline)
            Text(
                "Once iOS no longer asks, \(services.identity.displayName) also adds new copies by itself: what you copy while the keyboard is on the screen, and the last thing you copied before that. The clipboard button in the keyboard is then filled for a second."
            )
            .font(.subheadline)
            Text(
                "It keeps at most 50 copies for \(lifetime.words) each, on this iPhone only. All pictures together take at most 100 MB, and the oldest one goes first. If the keyboard is closed when a copy is due, the copy is erased the next time you open the keyboard or this app. Without Full Access, only the app can erase it."
            )
            .font(.subheadline)
            Text(
                "To pin or delete a copy, hold it in the keyboard. You can pin up to 20 more. A pinned copy stays until you unpin or delete it."
            )
            .font(.subheadline)
        }
        .themedRows()
        Section("Passwords") {
            Text(
                "\(services.identity.displayName) leaves out what an app marks as secret. But most passwords have no such mark on iPhone, even when they come from a password app or from Apple's Passwords. They join by themselves too, and are kept like any other text, also if you have pasted them into a hidden password field. After you have copied one, hold it in the keyboard and delete it."
            )
            .font(.subheadline)
        }
        .themedRows()
    }

    // MARK: On and off

    private var history: some View {
        Section {
            Toggle("Clipboard history", isOn: choice)
                .disabled(!reachesKeyboard)
                .accessibilityIdentifier("clipboard-history")
                .confirmationDialog(
                    "Turn off the clipboard history?", isPresented: $asksToTurnOff, titleVisibility: .visible
                ) {
                    Button("Turn off and erase", role: .destructive) { change(isOn: false) }
                } message: {
                    Text("This erases every copy in it, also the pinned ones.")
                }
            if !reachesKeyboard {
                Note(
                    "This build is not signed, so the keyboard cannot reach the app.",
                    "exclamationmark.triangle", .neutral)
            } else if services.isClipboardUnfinished {
                VStack(alignment: .leading, spacing: 4) {
                    Note(Text(problem), "exclamationmark.triangle", .warning)
                    Button("Try again") { carryOut { services.publishStatusAndErase() } }
                        .buttonStyle(.quiet)
                        .accessibilityIdentifier("clipboard-retry")
                }
            }
        }
        .themedRows()
    }

    /// Switching off erases, so it asks first. While it asks, the switch stays where the finger has put it.
    private var choice: Binding<Bool> {
        .init(
            get: { isOn && !asksToTurnOff },
            set: { if $0 { change(isOn: true) } else { asksToTurnOff = true } })
    }

    private var problem: LocalizedStringResource {
        "\(services.identity.displayName) could not finish this. Copies may still be there, or the keyboard does not know your choice yet. The app tries again each time you open it."
    }

    private func change(isOn: Bool) {
        hasCleared = false
        carryOut { services.changeClipboard(isOn: isOn) }
    }

    /// The first failure is announced when the warning appears. After another one the page looks the same, so say it
    /// again.
    private func carryOut(_ step: () -> Void) {
        let wasUnfinished = services.isClipboardUnfinished
        withAnimation { step() }
        if wasUnfinished, services.isClipboardUnfinished { announce(problem) }
    }

    // MARK: How it looks, and how long it stays

    private var look: some View {
        Section("Cards or list") {
            LayoutPicker(layout: services.settings.clipboard?.layout ?? .cards) { layout in
                carryOut { services.changeClipboard(layout: layout) }
            }
        }
        .themedRows()
    }

    private var time: some View {
        Section {
            Picker("Keep for", selection: chosenLifetime) {
                ForEach(ClipboardOptions.Lifetime.allCases, id: \.self) { Text($0.words).tag($0) }
            }
            .accessibilityIdentifier("clipboard-lifetime")
            .confirmationDialog(
                "Erase older copies now?", isPresented: asksToShorten, titleVisibility: .visible,
                presenting: shorterLifetime
            ) { shorter in
                Button("Keep for \(shorter.words)", role: .destructive) { keep(for: shorter) }
            } message: { shorter in
                Text("This erases every copy that is older than \(shorter.words). Pinned copies stay.")
            }
        } footer: {
            Text("The time begins when a copy joins the history. Pinned copies have no time.").themedFooter()
        }
        .themedRows()
    }

    /// A shorter time erases, so it asks first. While it asks, the row shows what the user has chosen.
    private var chosenLifetime: Binding<ClipboardOptions.Lifetime> {
        .init(
            get: { shorterLifetime ?? lifetime },
            set: { if $0.rawValue < lifetime.rawValue { shorterLifetime = $0 } else { keep(for: $0) } })
    }

    private var asksToShorten: Binding<Bool> {
        .init(get: { shorterLifetime != nil }, set: { if !$0 { shorterLifetime = nil } })
    }

    private func keep(for lifetime: ClipboardOptions.Lifetime) {
        guard lifetime != self.lifetime else { return }
        carryOut { services.changeClipboard(lifetime: lifetime) }
    }

    // MARK: Clear all

    private var clear: some View {
        Section {
            Button("Clear all", role: .destructive) { asksToClear = true }
                .foregroundStyle(EzraTheme.destructive)
                .accessibilityIdentifier("clipboard-clear")
                .confirmationDialog(
                    "Clear the clipboard history?", isPresented: $asksToClear, titleVisibility: .visible
                ) {
                    Button("Clear all", role: .destructive) { clearAll() }
                } message: {
                    Text("This erases every copy in it, also the pinned ones. The history stays on.")
                }
            if hasCleared { Note("Every copy was erased.", "checkmark", .success) }
        }
        .themedRows()
    }

    /// The page looks the same afterwards, so it says that it has happened. But only if it is true.
    private func clearAll() {
        hasCleared = false
        carryOut { services.clearClipboard() }
        guard !services.isClipboardUnfinished else { return }
        withAnimation { hasCleared = true }
        announce("Every copy was erased.")
    }

    // MARK: The question from iOS

    /// The setting appears in Settings only after iOS has asked once, so the way begins outside of Settings.
    private var stopAsking: some View {
        let guide = services.guide(to: .paste)
        let first = [
            String(
                localized:
                    "Copy a word in another app, open the clipboard in the keyboard, and tap Allow Paste"),
            String(localized: "Come back here and tap Open Settings"),
        ]
        // The keyboard cannot see the setting. It finds out from a copy that it can read without a question.
        let last = String(
            localized:
                "Copy another word and open the clipboard once more, so that new copies join by themselves from then on"
        )
        return Section {
            Text(
                "iOS asks each time \(services.identity.displayName) is about to add something that you copied in another app. You can stop that once it has asked for the first time. With the history on:"
            )
            .font(.subheadline)
            TapList(steps: first + guide.taps.filter { $0.target != .back }.map(\.words) + [last])
            SettingsButton()
        } header: {
            Text("Stop iOS from asking")
        } footer: {
            Text(guide.wayToApp).themedFooter()
        }
        .themedRows()
    }

    private func announce(_ text: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: text)).post()
    }
}

/// The two forms as small pictures, like the appearance in Customize.
private struct LayoutPicker: View {
    let layout: ClipboardOptions.Layout
    let choose: (ClipboardOptions.Layout) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stack =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        stack {
            button(.cards, "Cards")
            button(.list, "List")
        }
        // Without this, a tap anywhere in the row would press both.
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private func button(_ layout: ClipboardOptions.Layout, _ title: LocalizedStringKey) -> some View {
        let isChosen = layout == self.layout
        return Button {
            if !isChosen { choose(layout) }
        } label: {
            VStack(spacing: 8) {
                picture(of: layout)
                    .padding(8)
                    .frame(height: 68)
                    .frame(maxWidth: .infinity)
                    .background(EzraTheme.page)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(
                                isChosen ? EzraTheme.accent : EzraTheme.hairline, lineWidth: isChosen ? 2 : 1)
                    }
                Text(title)
                    .font(.footnote.weight(isChosen ? .semibold : .regular))
                    .foregroundStyle(isChosen ? EzraTheme.text : EzraTheme.muted)
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("clipboard-layout-\(layout.rawValue)")
    }

    /// As in the keyboard: three columns of cards, or one copy in each line.
    @ViewBuilder private func picture(of layout: ClipboardOptions.Layout) -> some View {
        switch layout {
        case .cards:
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(spacing: 5) {
                        copy(lines: [22, 14])
                        copy(lines: [18, 22])
                    }
                }
            }
        case .list:
            VStack(spacing: 5) {
                copy(lines: [70])
                copy(lines: [46])
                copy(lines: [60])
            }
        }
    }

    private func copy(lines: [CGFloat]) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(EzraTheme.card)
            .overlay(alignment: .leading) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(lines, id: \.self) { Capsule().fill(EzraTheme.muted).frame(width: $0, height: 3) }
                }
                .padding(.leading, 5)
            }
    }
}

extension ClipboardOptions.Lifetime {
    fileprivate var words: String {
        switch self {
        case .hour: String(localized: "1 hour")
        case .day: String(localized: "24 hours")
        case .week: String(localized: "7 days")
        }
    }
}
