import EzraAudio
import EzraIPC
import SwiftUI

struct CustomizeView: View {
    /// The pages that the keyboard can open too.
    enum Page: Hashable { case glossary, clipboard }

    let services: AppServices
    /// Also set by a link from the keyboard.
    @Binding var openPage: Page?
    let showModels: () -> Void

    var body: some View {
        @Bindable var settings = services.settings
        NavigationStack {
            Form {
                Section {
                    AppearancePicker(choice: $settings.appearance)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("The keyboard always matches the app you type in.")
                }
                .themedRows()

                Section("Dictation") {
                    Toggle(isOn: $settings.showsLiveWords) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Live words")
                            Text("Shows your words while you speak. Uses more battery.")
                                .font(.footnote).foregroundStyle(EzraTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("live-words-switch")
                    Toggle("Remove \"um\" and \"uh\"", isOn: $settings.removesFillers)
                        .accessibilityIdentifier("fillers")
                    glossary
                }
                .themedRows()

                Section("Keyboard") {
                    Toggle(isOn: $settings.hasGraphiteKeys) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Graphite keys")
                            Text("Keys with depth on a darker background, instead of flat ones.")
                                .font(.footnote).foregroundStyle(EzraTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("graphite-keys")
                    Toggle(isOn: $settings.splitsKeys) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Split keys when the phone is on its side")
                            Text("A gap in the middle brings the keys closer to your thumbs.")
                                .font(.footnote).foregroundStyle(EzraTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("split-keys")
                    Toggle(isOn: $settings.hasSmartPunctuation) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Smart punctuation")
                            Text("Types curly quotes, and a dash for two hyphens.")
                                .font(.footnote).foregroundStyle(EzraTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("smart-punctuation")
                }
                .themedRows()
                Section { clipboard }.themedRows()

                Section {
                    Toggle("Keyboard and dictation haptics", isOn: $settings.hapticsEnabled.animation())
                        .accessibilityIdentifier("haptics")
                    if settings.hapticsEnabled {
                        Picker("Key strength", selection: $settings.hapticStrength) {
                            Text("Subtle").tag(KeyboardOptions.HapticStrength.subtle)
                            Text("Standard").tag(KeyboardOptions.HapticStrength.standard)
                            Text("Crisp").tag(KeyboardOptions.HapticStrength.crisp)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("haptic-strength")
                    }
                } header: {
                    Text("Haptics")
                } footer: {
                    if settings.hapticsEnabled {
                        Text("Standard feels like Apple's keyboard.").themedFooter()
                    }
                }
                .themedRows()

                Section {
                    if !EzraFeatureFlags.dictatesInKeyboard {
                        Picker("Keep microphone ready", selection: $settings.sessionTimeout) {
                            ForEach(SessionTimeout.allCases) { Text($0.title).tag($0) }
                        }
                        .accessibilityIdentifier("session-timeout")
                    }
                    microphone
                    NavigationLink {
                        SetupView(services: services, showModels: showModels)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Setup")
                            Text(
                                EzraFeatureFlags.dictatesInKeyboard
                                    ? "Every step" : "Every step, and the microphone session"
                            )
                            .font(.footnote).foregroundStyle(EzraTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("setup")
                } header: {
                    Text("Microphone")
                } footer: {
                    Text(
                        EzraFeatureFlags.dictatesInKeyboard
                            ? "The microphone is on only while you dictate." : sessionExplanation
                    ).themedFooter()
                }
                .themedRows()

                Section("Privacy") {
                    fact("Speech becomes text on this iPhone, and never leaves it.", "lock.fill")
                    fact(
                        EzraFeatureFlags.dictatesInKeyboard
                            ? "The recording stays on this iPhone and is deleted once its text is ready. If there is no text yet, it is kept for one day at most, and deleted the next time the keyboard appears after that."
                            : "The recording stays on this iPhone and is deleted once its text is ready. If there is no text yet, it is kept for one day at most, and the app deletes it the next time it runs after that.",
                        "waveform")
                    fact(
                        "The words that the keyboard learns stay on this iPhone. You can see, change and erase them in Memory.",
                        "bookmark.fill")
                    fact("The internet is used only to download models.", "arrow.down.circle")
                }
                .themedRows()

                Section {
                    Toggle("Show the keyboard test", isOn: $settings.showsKeyboardTest)
                        .accessibilityIdentifier("keyboard-test")
                    if !EzraFeatureFlags.dictatesInKeyboard {
                        NavigationLink("Live words test") { LiveWordsTestView(test: services.liveWordsTest) }
                            .accessibilityIdentifier("live-words-test")
                    }
                } header: {
                    Text("For testing")
                } footer: {
                    Text(
                        "The keyboard test adds Test to the \"…\" at the top of the keyboard's clipboard. It listens for about two seconds to find out whether the keyboard can record without this app, and shows how much memory the keyboard uses. No sound is kept or sent."
                    ).themedFooter()
                }
                .themedRows()

                Section("About") {
                    Button("Show the introduction") { services.onboarding.startAgain() }
                        .accessibilityIdentifier("introduction")
                    DisclosureGroup("Spoken commands") {
                        LabeledContent("\"new line\"", value: String(localized: "Line break"))
                        LabeledContent("\"new paragraph\"", value: String(localized: "Empty line"))
                        Text("Pause before and after a command. English only.")
                            .font(.footnote).foregroundStyle(EzraTheme.muted)
                    }
                    .accessibilityIdentifier("spoken-commands")
                    NavigationLink("Third-party notices") { ThirdPartyNoticesView() }
                        .accessibilityIdentifier("third-party-notices")
                    LabeledContent("Version") { Text(AppVersion.short).monospacedDigit() }
                }
                .themedRows()
            }
            .endsAboveTabBar()
            .themedPage()
            .navigationTitle("Customize")
            .navigationDestination(item: $openPage) { page in
                switch page {
                case .glossary: GlossaryView(library: services.glossary)
                case .clipboard: ClipboardSettingsView(services: services)
                }
            }
        }
    }

    private var glossary: some View {
        row(
            "Glossary", "Corrects names and terms after transcription",
            Badge("\(services.glossary.entries.count) entries", tone: .accent), opens: .glossary
        )
        .accessibilityIdentifier("glossary")
    }

    private var clipboard: some View {
        let isOn = services.settings.clipboard?.isOn == true
        return row(
            "Clipboard", "Keeps what you copy, to insert it again with a tap",
            isOn ? Badge("On", tone: .accent) : Badge("Off", tone: .neutral), opens: .clipboard
        )
        .accessibilityIdentifier("clipboard-settings")
    }

    /// A row that opens a page, and says what matters most about it.
    private func row(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ badge: Badge, opens page: Page
    ) -> some View {
        Button {
            openPage = page
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.footnote).foregroundStyle(EzraTheme.muted)
                }
                Spacer()
                badge
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(EzraTheme.muted)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(EzraTheme.text)
    }

    @ViewBuilder private var microphone: some View {
        LabeledContent("Permission") {
            switch services.microphone {
            case .granted: Badge("Allowed", "checkmark", tone: .success)
            case .notAsked: Badge("Not asked yet", tone: .neutral)
            case .denied: Badge("Not allowed", tone: .error)
            }
        }
        .accessibilityIdentifier("microphone-permission")
        switch services.microphone {
        case .granted: EmptyView()
        case .notAsked: Button("Allow the microphone") { Task { await services.requestMicrophone() } }
        case .denied: SettingsButton()
        }
    }

    private func fact(_ text: LocalizedStringKey, _ symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(EzraTheme.accent).accessibilityHidden(true)
        }
        .font(.subheadline)
    }

    private var sessionExplanation: LocalizedStringResource {
        if services.settings.sessionTimeout == .off {
            "The microphone turns off after each dictation, and each dictation from the keyboard opens this app."
        } else if services.session.activity.isAllowed {
            "After a dictation the microphone stays on for this long, so that you can dictate again without opening this app. It never stays on for more than an hour. Only what you dictate is kept."
        } else {
            "After a dictation the microphone stays on for this long, but never for more than an hour. Live Activities are off, so the Lock Screen does not show it. You can end the session in Setup."
        }
    }
}

/// Three cards that show a small page of the app in the colours of each choice.
private struct AppearancePicker: View {
    @Binding var choice: AppSettings.Appearance
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            card(.dark, "Dark")
            card(.system, "System")
            card(.light, "Light")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private func card(_ appearance: AppSettings.Appearance, _ title: LocalizedStringKey) -> some View {
        let isChosen = choice == appearance
        return Button {
            choice = appearance
        } label: {
            VStack(spacing: 8) {
                preview(appearance)
                    .frame(height: 52)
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
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("appearance-\(appearance.rawValue)")
    }

    @ViewBuilder private func preview(_ appearance: AppSettings.Appearance) -> some View {
        switch appearance {
        case .dark: Page().environment(\.colorScheme, .dark)
        case .light: Page().environment(\.colorScheme, .light)
        case .system:
            Page().environment(\.colorScheme, .dark)
                .overlay {
                    Page().environment(\.colorScheme, .light)
                        .mask(alignment: .trailing) {
                            GeometryReader { space in
                                Rectangle().frame(width: space.size.width / 2).offset(x: space.size.width / 2)
                            }
                        }
                }
        }
    }

    /// A title, a card and the lines of a page.
    private struct Page: View {
        var body: some View {
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(EzraTheme.text).frame(width: 26, height: 5)
                RoundedRectangle(cornerRadius: 3).fill(EzraTheme.card).frame(height: 16)
                    .overlay(alignment: .leading) {
                        Circle().fill(EzraTheme.accent).frame(width: 6, height: 6).padding(.leading, 5)
                    }
                Capsule().fill(EzraTheme.muted).frame(width: 40, height: 3)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(EzraTheme.page)
        }
    }
}
