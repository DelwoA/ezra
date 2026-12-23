import SwiftUI

struct SettingsView: View {
    let services: AppServices
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var settings = services.settings
        NavigationStack {
            Form {
                Section {
                    Picker("Keep microphone ready", selection: $settings.sessionTimeout) {
                        ForEach(SessionTimeout.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("session-timeout")
                    microphone
                } header: {
                    Text("Microphone")
                } footer: {
                    Text(sessionExplanation)
                        .themedFooter()
                }
                .themedRows()

                Section("Text") {
                    NavigationLink {
                        GlossaryView(library: services.glossary)
                    } label: {
                        LabeledContent("Glossary", value: services.glossary.entries.count.formatted())
                    }
                    .accessibilityHint("Words that are corrected after transcription")
                    .accessibilityIdentifier("glossary")
                }
                .themedRows()

                Section("Privacy") {
                    fact("Speech becomes text on this iPhone, and never leaves it.", "iphone")
                    fact("Recordings are kept in memory only until they are transcribed.", "waveform")
                    fact("The internet is used only to download models.", "arrow.down.circle")
                }
                .themedRows()

                Section("About") {
                    LabeledContent("App", value: services.identity.displayName)
                    LabeledContent("Version", value: version)
                }
                .themedRows()
            }
            .themedPage()
            .navigationTitle("Settings")
        }
    }

    @ViewBuilder private var microphone: some View {
        LabeledContent("Permission") {
            switch services.microphone {
            case .granted: Text("Allowed")
            case .notAsked: Text("Not asked yet")
            case .denied: Text("Not allowed")
            }
        }
        .accessibilityIdentifier("microphone-permission")
        switch services.microphone {
        case .granted: EmptyView()
        case .notAsked: Button("Allow the microphone") { Task { await services.requestMicrophone() } }
        case .denied: Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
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
            "After a dictation the microphone stays on for this long, but never for more than an hour. Live Activities are off, so the Lock Screen does not show it. You can end the session on the Keyboard page."
        }
    }

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }
}
