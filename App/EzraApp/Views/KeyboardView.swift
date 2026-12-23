import EzraIPC
import SwiftUI

/// The first page: what is left to set up, the session, a field to try the keyboard, and its options.
struct KeyboardView: View {
    let services: AppServices
    let showModels: () -> Void
    @State private var sample = ""

    var body: some View {
        @Bindable var settings = services.settings
        NavigationStack {
            Form {
                SetupSection(services: services, showModels: showModels).themedRows()

                Section {
                    SessionRow(services: services)
                } header: {
                    Text("Session")
                } footer: {
                    Text(
                        "During a session the microphone stays ready, so the keyboard can dictate without opening this app."
                    )
                    .themedFooter()
                }
                .themedRows()

                Section("Test the keyboard") {
                    TextField("Tap here, then hold the globe key", text: $sample, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("sample")
                }
                .themedRows()

                Section {
                    Picker("Default mode", selection: $settings.defaultMode) {
                        Text("Prompt").tag(DictationMode.prompt)
                        Text("Dictation").tag(DictationMode.dictation)
                    }
                    .accessibilityIdentifier("default-mode")
                    Toggle("Remove \"um\" and \"uh\"", isOn: $settings.removesFillers)
                        .accessibilityIdentifier("fillers")
                    Toggle("Haptics", isOn: $settings.hapticsEnabled)
                } header: {
                    Text("Options")
                } footer: {
                    Text(
                        "Prompt mode is made for AI prompts and removes filler words, if that is on. Dictation mode keeps your wording. You can also switch the mode in the keyboard."
                    )
                    .themedFooter()
                }
                .themedRows()
            }
            .themedPage()
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(services.identity.displayName)
        }
    }
}

/// Three steps while something is missing, and one line when all is done.
private struct SetupSection: View {
    let services: AppServices
    let showModels: () -> Void
    @Environment(\.openURL) private var openURL

    private var library: ModelLibrary { services.library }
    private var isKeyboardSeen: Bool {
        if case .lastSeen = services.keyboard.presence { true } else { false }
    }
    private var hasMicrophone: Bool { services.microphone == .granted }
    private var hasModel: Bool { !services.dictation.needsModel || library.hasUsableModel }

    var body: some View {
        Section {
            if isKeyboardSeen, hasMicrophone, hasModel {
                Label {
                    Text("Ready to dictate").font(.headline)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(EzraTheme.accent)
                }
                .accessibilityIdentifier("setup-done")
            } else {
                SetupStep(number: 1, title: "Add the keyboard", isDone: isKeyboardSeen) {
                    Text(
                        "In Settings, tap Keyboards. Turn on \(services.identity.displayName), then Allow Full Access."
                    )
                    openSettings
                }
                SetupStep(number: 2, title: "Allow the microphone", isDone: hasMicrophone) {
                    Text("The app listens only during a dictation or a session.")
                    if services.microphone == .denied {
                        openSettings
                    } else {
                        Button("Allow") { Task { await services.requestMicrophone() } }
                            .buttonStyle(.accent)
                    }
                }
                SetupStep(number: 3, title: "Get a speech model", isDone: hasModel) { modelStep }
            }
            fullAccess
        } header: {
            Text("Setup")
        } footer: {
            Text(
                "The keyboard needs Full Access to talk to this app, and never uses the internet. Without it you can still type, but not dictate."
            )
            .themedFooter()
        }
    }

    private var openSettings: some View {
        Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            .buttonStyle(.accent)
    }

    @ViewBuilder private var modelStep: some View {
        switch library.engineState {
        case .preparing(let id):
            ProgressView("Preparing \(library.name(of: id)). Keep the app open.")
        case .idle where !library.downloads.isEmpty:
            ProgressView("Downloading. You can leave the app.", value: library.downloadFraction)
        case .failed(let id, let message):
            Text("\(library.name(of: id)) could not be prepared")
            Text(message)
            Button("Show models", action: showModels).buttonStyle(.accent)
        case .idle, .ready:
            Text("Download one to start. After that, dictation works offline.")
            Button("Show models", action: showModels).buttonStyle(.accent)
        }
    }

    /// The app cannot read this setting. It knows only when the keyboard last wrote to the shared folder.
    private var fullAccess: some View {
        LabeledContent("Full Access") {
            switch services.keyboard.presence {
            case .noSharedFolder: Text("Not available in this build")
            case .notSeen: Text("Not seen yet")
            case .lastSeen(let date): Text("On, \(date, format: .dateTime.day().month().hour().minute())")
            case .unreadable: Text("Shared file cannot be read")
            }
        }
        .accessibilityHint("When the keyboard was last used with Full Access")
        .accessibilityIdentifier("full-access")
    }
}

private struct SetupStep<Content: View>: View {
    let number: Int
    let title: LocalizedStringKey
    let isDone: Bool
    @ViewBuilder let content: Content

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).foregroundStyle(isDone ? EzraTheme.muted : EzraTheme.text)
                if !isDone {
                    Group { content }.font(.subheadline).foregroundStyle(EzraTheme.secondary)
                }
            }
        } icon: {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(EzraTheme.accent)
                .accessibilityLabel(isDone ? "Done" : "Step \(number)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("step-\(number)")
    }
}

/// Says whether the microphone is on, and turns it on or off without a dictation.
private struct SessionRow: View {
    let services: AppServices

    private var session: SessionController { services.session }
    private var isOn: Bool { session.expiresAt != nil }
    private var isOff: Bool { services.settings.sessionTimeout == .off }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveRow {
                HStack(spacing: 8) {
                    Circle().fill(isOn ? EzraTheme.accent : EzraTheme.muted).frame(width: 8, height: 8)
                    status
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isOn ? EzraTheme.accentSoft : EzraTheme.raised, in: .capsule)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("session-status")
                Spacer(minLength: 8)
                if isOn {
                    Button("End") { session.end(.stopped) }
                        .buttonStyle(.quiet)
                        .accessibilityLabel("End session")
                        .accessibilityHint("Turns the microphone off")
                        .accessibilityIdentifier("end-session")
                } else {
                    Button("Start") { Task { await services.startSession() } }
                        .buttonStyle(.accent)
                        .disabled(isOff)
                        .accessibilityLabel("Start session")
                        .accessibilityHint("Turns the microphone on")
                        .accessibilityIdentifier("start-session")
                }
            }
            if let reason { Text(reason).font(.footnote).foregroundStyle(EzraTheme.muted) }
        }
    }

    @ViewBuilder private var status: some View {
        if let expiresAt = session.expiresAt {
            if session.isInUse {
                Text("Listening")
            } else {
                Text("Ready until \(expiresAt, format: .dateTime.hour().minute())")
            }
        } else {
            Text("Microphone off")
        }
    }

    private var reason: LocalizedStringKey? {
        if isOff { return "Sessions are off in Settings, so each dictation opens this app." }
        if !isOn, services.microphone == .denied {
            return "Allow the microphone in Settings to start a session."
        }
        return switch session.lastEnd {
        case .interrupted: "The session ended because of a call, another app or a change of the microphone."
        case .needsForeground: "iOS did not allow transcription in the background."
        case .expired, .stopped, nil: nil
        }
    }
}
