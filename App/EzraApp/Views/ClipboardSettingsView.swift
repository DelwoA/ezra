import EzraIPC
import EzraSetup
import SwiftUI

/// Switches the clipboard history on and off, and clears it.
///
/// What the history keeps stands above the switch, because copies can hold passwords. The page shows no copies and
/// does not say how many there are: the app never opens them.
///
/// No row and no link leads here until the keyboard can show the copies.
struct ClipboardSettingsView: View {
    let services: AppServices
    @State private var asksToTurnOff = false
    @State private var asksToClear = false
    /// Only until the user leaves the page or the app, because the keyboard may add the next copy then.
    @State private var hasCleared = false
    @Environment(\.scenePhase) private var scenePhase

    private var isOn: Bool { services.settings.clipboard?.isOn == true }
    private var reachesKeyboard: Bool { services.keyboard.presence != .noSharedFolder }

    var body: some View {
        Form {
            explanation
            history
            if isOn { clear }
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
                "Each time you open the clipboard in the keyboard, \(services.identity.displayName) adds the last text or link you copied, so that a tap can insert it again. This includes what you copied on your other Apple devices nearby. Images and files are not kept."
            )
            .font(.subheadline)
            Text(
                "It keeps at most 50 copies for 24 hours each, on this iPhone only. If the keyboard is closed when a copy is due, the copy is erased the next time you open the keyboard or this app. Without Full Access, only the app can erase it."
            )
            .font(.subheadline)
        }
        .themedRows()
        Section("Passwords") {
            Text(
                "\(services.identity.displayName) leaves out what an app marks as secret. But most passwords have no such mark on iPhone, even when they come from a password app or from Apple's Passwords. They are kept like any other text if you open the clipboard before you copy something else, also if you have pasted them into a hidden password field. Clear the history after that."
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
                    Text("This erases every copy in it.")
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
                    Text("This erases every copy in it. The history stays on.")
                }
            if hasCleared { Note("Every copy was erased.", "checkmark", .success) }
        }
        .themedRows()
    }

    /// The page looks the same afterwards, so it says that it has happened. But only if it is true.
    private func clearAll() {
        change(isOn: true)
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
        return Section {
            Text(
                "iOS asks each time \(services.identity.displayName) is about to add something that you copied in another app. You can stop that once it has asked for the first time. With the history on:"
            )
            .font(.subheadline)
            TapList(steps: first + guide.taps.filter { $0.target != .back }.map(\.words))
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
