import EzraAudio
import EzraIPC
import SwiftUI

struct CustomizeView: View {
    let services: AppServices
    /// Also set by the keyboard's shortcut.
    @Binding var showsGlossary: Bool
    let showModels: () -> Void

    var body: some View {
        @Bindable var settings = services.settings
        NavigationStack {
            Form {
                Section("Appearance") {
                    AppearancePicker(choice: $settings.appearance)
                }
                .themedRows()

                Section("Dictation") {
                    Toggle("Remove \"um\" and \"uh\"", isOn: $settings.removesFillers)
                        .accessibilityIdentifier("fillers")
                    glossary
                }
                .themedRows()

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
                }
                .themedRows()

                Section {
                    Picker("Keep microphone ready", selection: $settings.sessionTimeout) {
                        ForEach(SessionTimeout.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("session-timeout")
                    microphone
                    NavigationLink {
                        SetupView(services: services, showModels: showModels)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Setup")
                            Text("Every step, and the microphone session")
                                .font(.footnote).foregroundStyle(EzraTheme.muted)
                        }
                    }
                    .accessibilityIdentifier("setup")
                } header: {
                    Text("Microphone")
                } footer: {
                    Text(sessionExplanation).themedFooter()
                }
                .themedRows()

                Section("Privacy") {
                    fact("Speech becomes text on this iPhone, and never leaves it.", "lock.fill")
                    fact("Recordings are kept in memory only until they are transcribed.", "waveform")
                    fact("The internet is used only to download models.", "arrow.down.circle")
                }
                .themedRows()

                Section {
                    Toggle("Show the keyboard test", isOn: $settings.showsKeyboardTest)
                        .accessibilityIdentifier("keyboard-test")
                    if let tester = services.languageModelTester {
                        NavigationLink("Language model test") {
                            LanguageModelTestView(tester: tester, settings: services.settings)
                        }
                        .accessibilityIdentifier("language-model-test")
                    }
                    NavigationLink("Live words test") { LiveWordsTestView(test: services.liveWordsTest) }
                        .accessibilityIdentifier("live-words-test")
                } header: {
                    Text("For testing")
                } footer: {
                    Text(
                        "The keyboard test adds Test to the \"…\" button of the keyboard. It listens for about two seconds to find out whether the keyboard can record without this app, and shows how much memory the keyboard uses. No sound is kept or sent."
                    ).themedFooter()
                }
                .themedRows()

                Section("About") {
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
            .navigationDestination(isPresented: $showsGlossary) {
                GlossaryView(library: services.glossary)
            }
        }
    }

    private var glossary: some View {
        Button {
            showsGlossary = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glossary")
                    Text("Corrects names and terms after transcription")
                        .font(.footnote).foregroundStyle(EzraTheme.muted)
                }
                Spacer()
                Badge("\(services.glossary.entries.count) entries", tone: .accent)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(EzraTheme.muted)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .foregroundStyle(EzraTheme.text)
        .accessibilityIdentifier("glossary")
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

/// Three cards that show a few keys in the colours of each choice.
private struct AppearancePicker: View {
    @Binding var choice: KeyboardOptions.Appearance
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

    private func card(_ appearance: KeyboardOptions.Appearance, _ title: LocalizedStringKey) -> some View {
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

    @ViewBuilder private func preview(_ appearance: KeyboardOptions.Appearance) -> some View {
        switch appearance {
        case .dark: Keys().environment(\.colorScheme, .dark)
        case .light: Keys().environment(\.colorScheme, .light)
        case .system:
            Keys().environment(\.colorScheme, .dark)
                .overlay {
                    Keys().environment(\.colorScheme, .light)
                        .mask(alignment: .trailing) {
                            GeometryReader { space in
                                Rectangle().frame(width: space.size.width / 2).offset(x: space.size.width / 2)
                            }
                        }
                }
        }
    }

    private struct Keys: View {
        var body: some View {
            VStack(spacing: 5) {
                HStack {
                    Spacer()
                    Circle().fill(EzraTheme.accent).frame(width: 9, height: 9)
                }
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 2).fill(EzraTheme.key).frame(height: 10)
                        }
                    }
                }
            }
            .padding(7)
            .frame(maxHeight: .infinity)
            .background(EzraTheme.page)
        }
    }
}
