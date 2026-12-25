import EzraIPC
import EzraSetup
import SwiftUI

/// Every step of the setup in detail. The home page shows only what is missing.
struct SetupView: View {
    let services: AppServices
    let showModels: () -> Void
    @State private var showsSteps = false

    private var library: ModelLibrary { services.library }
    private var facts: SetupFacts { services.setup }
    private var isReady: Bool { facts.gap == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                intro
                if case .preparing(isAfterUpdate: true) = services.modelStage { updateCard }
                if isReady { ReadyCard(services: services, showsSteps: $showsSteps) }
                if !isReady || showsSteps {
                    checklist
                    if facts.keyboard.fullAccess != .on || showsSteps { walkthrough }
                }
            }
            .padding(16)
        }
        .endsAboveTabBar()
        .background(EzraTheme.page)
        .navigationTitle("Setup")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Badge("100% on-device", "lock.fill", tone: .success)
            Text("Private Whisper dictation inside any app. Your voice never leaves this iPhone.")
                .font(.subheadline)
                .foregroundStyle(EzraTheme.secondary)
        }
    }

    private var updateCard: some View {
        HStack(spacing: 12) {
            ProgressView().tint(EzraTheme.accent)
            Text(
                "After an update, iOS prepares the speech model for this iPhone again. Keep the app open for a minute or two."
            )
            .font(.subheadline)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    // MARK: What is missing

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 14) {
            CheckRow(title: "Speech model", symbol: "waveform") {
                modelDetail
            } trailing: {
                modelStatus
            }
            .accessibilityIdentifier("step-model")
            Divider().overlay(EzraTheme.hairline)
            CheckRow(title: "Microphone", symbol: "mic") {
                Text(
                    EzraFeatureFlags.dictatesInKeyboard
                        ? "Used only while you dictate. iOS shows an orange dot while it is on."
                        : "Used only for a dictation, a session or the keyboard test. iOS shows an orange dot while it is on."
                )
            } trailing: {
                switch services.microphone {
                case .granted: Badge("Allowed", "checkmark", tone: .success)
                case .notAsked:
                    Button("Allow mic") { Task { await services.requestMicrophone() } }.buttonStyle(.accent)
                case .denied: SettingsButton().buttonStyle(.accent)
                }
            }
            .accessibilityIdentifier("step-microphone")
            Divider().overlay(EzraTheme.hairline)
            CheckRow(title: "Keyboard and Full Access", symbol: "keyboard") {
                keyboardDetail
            } trailing: {
                switch services.keyboard.presence {
                case .noSharedFolder: Badge("Typing only", tone: .neutral)
                case .unreadable: Badge("Cannot be read", tone: .error)
                case .lastSeen, .notSeen:
                    if facts.keyboard.fullAccess == .on {
                        Badge("Active", "checkmark", tone: .success)
                    } else {
                        Badge("Setup needed", tone: .warning)
                    }
                }
            }
            .accessibilityIdentifier("full-access")
        }
        .card()
    }

    /// The app cannot read this setting. It knows only when the keyboard last wrote to the shared folder.
    @ViewBuilder private var keyboardDetail: some View {
        switch services.keyboard.presence {
        case .lastSeen(let date): Text("Last seen \(date, format: .relative(presentation: .named))")
        case .notSeen: Text("Not seen yet. Follow the steps below, then open the keyboard once.")
        case .noSharedFolder: Text("This build is not signed, so the keyboard cannot reach the app.")
        case .unreadable: Text("The shared file cannot be read.")
        }
    }

    @ViewBuilder private var modelStatus: some View {
        switch library.engineState {
        case _ where !services.dictation.needsModel: Badge("Ready", "checkmark", tone: .success)
        case .ready: Badge("Ready", "checkmark", tone: .success)
        case .preparing: ProgressView().tint(EzraTheme.accent)
        case .idle where !library.downloads.isEmpty:
            Text(library.downloadFraction, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
        case .idle, .failed:
            Button("Choose model", action: showModels).buttonStyle(.accent)
        }
    }

    @ViewBuilder private var modelDetail: some View {
        switch library.engineState {
        case _ where !services.dictation.needsModel: Text("Made-up speech for a demonstration")
        case .ready(let id): Text(library.name(of: id))
        case .preparing(let id): Text("Preparing \(library.name(of: id)). Keep the app open.")
        case .idle where !library.downloads.isEmpty: Text("Downloading. You can leave the app.")
        case .idle: Text("Download one to start. After that, dictation works offline.")
        case .failed(let id, let message): Text("\(library.name(of: id)): \(message)")
        }
    }

    private var walkthrough: some View {
        let guide = services.guide(to: .keyboard)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Turn on the keyboard").font(.headline).accessibilityAddTraits(.isHeader)
            TapList(taps: guide.taps)
            Text(guide.wayToApp).font(.footnote).foregroundStyle(EzraTheme.muted)
            Text("Full Access lets the keyboard talk to this app. The keyboard never uses the internet.")
                .font(.subheadline)
            SettingsButton("Open Keyboard Settings").buttonStyle(.wideAccent)
            Text("Without Full Access you can still type everywhere, but not dictate.")
                .font(.footnote)
                .foregroundStyle(EzraTheme.muted)
        }
        .card()
    }
}

extension URL {
    /// This app's page in the Settings app.
    static let appSettings = URL(string: UIApplication.openSettingsURLString)!
}

/// Opens this app's page in Settings.
struct SettingsButton: View {
    private let title: LocalizedStringKey
    @Environment(\.openURL) private var openURL

    init(_ title: LocalizedStringKey = "Open Settings") { self.title = title }

    var body: some View {
        Button(title) { openURL(.appSettings) }
    }
}

private struct CheckRow<Detail: View, Trailing: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    @ViewBuilder let detail: Detail
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            AdaptiveRow {
                Label {
                    Text(title).font(.body.weight(.medium))
                } icon: {
                    Image(systemName: symbol).foregroundStyle(EzraTheme.accent).accessibilityHidden(true)
                }
                Spacer(minLength: 8)
                trailing
            }
            .frame(minHeight: 32)
            detail.font(.footnote).foregroundStyle(EzraTheme.muted)
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: Ready

/// One card instead of the list, once nothing is missing.
private struct ReadyCard: View {
    let services: AppServices
    @Binding var showsSteps: Bool

    private var session: SessionController { services.session }
    private var isOn: Bool { session.expiresAt != nil }
    private var isOff: Bool { services.settings.sessionTimeout == .off }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Tone.success.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(services.identity.displayName) is ready")
                        .font(.headline)
                        .accessibilityIdentifier("setup-done")
                    summary.font(.footnote).foregroundStyle(EzraTheme.muted)
                }
            }
            if !EzraFeatureFlags.dictatesInKeyboard { microphone }
            Button {
                withAnimation { showsSteps.toggle() }
            } label: {
                HStack {
                    Text(showsSteps ? "Hide setup steps" : "View setup steps")
                    Spacer()
                    Image(systemName: showsSteps ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(EzraTheme.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.vertical, -8)
            .accessibilityIdentifier("setup-steps")
        }
        .card()
    }

    /// Turns the microphone on and off, for an app that records for the keyboard.
    @ViewBuilder private var microphone: some View {
        Divider().overlay(EzraTheme.hairline)
        AdaptiveRow {
            HStack(spacing: 8) {
                Circle().fill(isOn ? Tone.success.color : EzraTheme.muted).frame(width: 8, height: 8)
                status
            }
            .font(.subheadline.weight(.medium))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("session-status")
            Spacer(minLength: 8)
            if isOn {
                Button("End session", role: .destructive) { session.end(.stopped) }
                    .buttonStyle(.quiet)
                    .accessibilityHint("Turns the microphone off")
                    .accessibilityIdentifier("end-session")
            } else {
                Button("Start session") { Task { await services.startSession() } }
                    .buttonStyle(.quiet)
                    .disabled(isOff)
                    .accessibilityHint("Turns the microphone on")
                    .accessibilityIdentifier("start-session")
            }
        }
        Text(explanation).font(.footnote).foregroundStyle(EzraTheme.muted)
    }

    private var summary: Text {
        guard let id = services.library.readyModelID else { return Text("Full Access active, mic allowed") }
        return Text("\(services.library.name(of: id)), Full Access active, mic allowed")
    }

    @ViewBuilder private var status: some View {
        if let expiresAt = session.expiresAt {
            if session.isInUse || expiresAt <= .now {
                Text("Listening")
            } else {
                Text("Mic ready for \(Text(timerInterval: Date.now...expiresAt).monospacedDigit())")
            }
        } else {
            Text("Mic off")
        }
    }

    private var explanation: LocalizedStringKey {
        if isOff { return "Sessions are off in Customize, so each dictation opens this app." }
        return switch session.lastEnd {
        case .interrupted: "The session ended because of a call, another app or a change of the microphone."
        case .needsForeground: "iOS did not allow transcription in the background."
        case .expired, .stopped, nil:
            "During a session the microphone stays on, so the keyboard can dictate without opening this app."
        }
    }
}
