import EzraAudio
import SwiftUI

struct SettingsView: View {
    let services: AppServices
    @State private var sample = ""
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
                    Toggle("Haptics", isOn: $settings.hapticsEnabled)
                    NavigationLink {
                        GlossaryView(library: services.glossary)
                    } label: {
                        LabeledContent("Glossary", value: services.glossary.entries.count.formatted())
                    }
                    .accessibilityIdentifier("glossary")
                } header: {
                    Text("Dictation")
                } footer: {
                    Text(
                        "The microphone setting is saved now, but has no effect yet. For now, each dictation from the keyboard opens this app."
                    )
                }

                Section {
                    keyboardStatus
                    step(1, "Open Settings, then Keyboards.")
                    step(2, "Turn on \(services.identity.displayName).")
                    step(
                        3,
                        "Turn on Allow Full Access. The keyboard needs it to talk to this app, and never uses the internet."
                    )
                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    TextField("Try the keyboard here", text: $sample)
                        .accessibilityIdentifier("sample")
                } header: {
                    Text("Keyboard")
                } footer: {
                    Text("Without Full Access the keyboard still types, but it cannot dictate.")
                }

                Section {
                    LabeledContent("Microphone") {
                        Text(MicrophoneSource.isPermissionGranted ? "Allowed" : "Not allowed yet")
                    }
                    LabeledContent("Version", value: version)
                } header: {
                    Text("About")
                } footer: {
                    Text(
                        "Your voice stays on this iPhone. Recordings are kept in memory only until they are transcribed."
                    )
                }
            }
            .navigationTitle("Settings")
        }
    }

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    @ViewBuilder private var keyboardStatus: some View {
        switch services.keyboard.presence {
        case .noSharedFolder: LabeledContent("Status", value: "Not available in this build")
        case .notSeen: LabeledContent("Status", value: "Not seen with Full Access yet")
        case .lastSeen(let date):
            LabeledContent("Last seen") {
                Text(date, format: .dateTime.day().month().hour().minute())
            }
        case .unreadable: LabeledContent("Status", value: "Shared file cannot be read")
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "\(number).circle")
        }
    }
}
