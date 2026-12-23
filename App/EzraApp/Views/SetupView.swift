import SwiftUI

/// The first page: what is missing, or that all is ready, and a field to try the keyboard.
struct SetupView: View {
    let services: AppServices
    let showModels: () -> Void
    @State private var showsSteps = false
    @FocusState private var isPadFocused: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// In landscape the title and the keyboard leave less than 100 points, enough for a small pad alone.
    private var showsOnlyPad: Bool { isPadFocused && verticalSizeClass == .compact }

    private var library: ModelLibrary { services.library }
    private var isKeyboardSeen: Bool {
        if case .lastSeen = services.keyboard.presence { true } else { false }
    }
    private var hasMicrophone: Bool { services.microphone == .granted }
    private var hasModel: Bool { !services.dictation.needsModel || library.hasUsableModel }
    private var isReady: Bool { isKeyboardSeen && hasMicrophone && hasModel }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView { cards }
                    // iOS scrolls to a field only for the keyboard that appears first. Here the user switches to
                    // another one, and a keyboard also grows after it appears, once it has loaded.
                    .onScrollGeometryChange(for: CGFloat.self, of: \.contentInsets.bottom) { _, _ in
                        guard isPadFocused else { return }
                        withAnimation { scroller.scrollTo("test-pad", anchor: .bottom) }
                    }
            }
            // The keyboard covers the tab bar, and needs the room.
            .endsAboveTabBar(!isPadFocused)
            .background(EzraTheme.page)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(services.identity.displayName)
        }
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !showsOnlyPad { steps }
            TestPad(
                dictation: services.dictation, keyboardName: services.identity.displayName,
                isSmall: showsOnlyPad, isFocused: $isPadFocused
            )
            .id("test-pad")
        }
        .padding(16)
    }

    @ViewBuilder private var steps: some View {
        intro
        if library.isAfterUpdate, case .preparing(let id) = library.engineState {
            updateCard(library.name(of: id))
        }
        if isReady { ReadyCard(services: services, showsSteps: $showsSteps) }
        if !isReady || showsSteps {
            checklist
            if !isKeyboardSeen || showsSteps { walkthrough }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Badge("100% on-device", "lock.fill", tone: .success)
            Text("Private Whisper dictation inside any app. Your voice never leaves this iPhone.")
                .font(.subheadline)
                .foregroundStyle(EzraTheme.secondary)
        }
    }

    private func updateCard(_ name: String) -> some View {
        HStack(spacing: 12) {
            ProgressView().tint(EzraTheme.accent)
            Text(
                "iOS was updated, so it prepares \(name) for this iPhone again. Keep the app open for a minute or two."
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
                    """
                    Used only for a dictation, a session or the keyboard test. \
                    iOS shows an orange dot while it is on.
                    """)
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
                case .lastSeen: Badge("Active", "checkmark", tone: .success)
                case .notSeen: Badge("Setup needed", tone: .warning)
                case .noSharedFolder: Badge("Typing only", tone: .neutral)
                case .unreadable: Badge("Cannot be read", tone: .error)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Turn on the keyboard").font(.headline).accessibilityAddTraits(.isHeader)
            step(1, Text("Open **Settings**, then **Keyboards**"))
            step(2, Text("Turn on **\(services.identity.displayName)**"))
            step(
                3,
                Text(
                    "Turn on **Allow Full Access**. It lets the keyboard talk to this app. The keyboard never uses the internet."
                ))
            SettingsButton("Open Keyboard Settings").buttonStyle(.wideAccent)
            Text("Without Full Access you can still type everywhere, but not dictate.")
                .font(.footnote)
                .foregroundStyle(EzraTheme.muted)
        }
        .card()
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number, format: .number)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(EzraTheme.accent)
                .frame(minWidth: 24, minHeight: 24)
                .background(Tone.accent.soft, in: .circle)
            text.font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opens this app's page in Settings.
struct SettingsButton: View {
    private let title: LocalizedStringKey
    @Environment(\.openURL) private var openURL

    init(_ title: LocalizedStringKey = "Open Settings") { self.title = title }

    var body: some View {
        Button(title) { openURL(URL(string: UIApplication.openSettingsURLString)!) }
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

/// One card instead of the list, once nothing is missing. It also turns the microphone on and off.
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

// MARK: Trying it

private struct TestPad: View {
    let dictation: DictationController
    let keyboardName: String
    /// Two lines and nothing else.
    let isSmall: Bool
    @State private var text = ""
    @State private var isConnected = false
    @FocusState.Binding var isFocused: Bool

    var body: some View {
        // The field keeps its place in this stack, or it would lose the keyboard when the phone turns.
        VStack(alignment: .leading, spacing: 12) {
            if !isSmall {
                HStack {
                    Text("Quick Test Pad").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Clear") {
                        text = ""
                        isConnected = false
                    }
                    .font(.subheadline.weight(.medium))
                    .opacity(text.isEmpty ? 0 : 1)
                    .disabled(text.isEmpty)
                    .accessibilityIdentifier("sample-clear")
                }
            }
            TextField(
                "Sample text", text: $text,
                prompt: Text(
                    "Tap here, switch to \(keyboardName) with the globe key, then tap the orange mic."
                )
                .foregroundStyle(EzraTheme.muted), axis: .vertical
            )
            .lineLimit(isSmall ? 2...2 : 4...10)
            .focused($isFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, isSmall ? 8 : 12)
            .background(EzraTheme.well, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isFocused ? EzraTheme.accent : EzraTheme.hairline)
            }
            // The padding belongs to the field too.
            .onTapGesture { isFocused = true }
            .accessibilityIdentifier("sample")
            if isConnected, !isSmall {
                Badge("The keyboard is connected and works", "checkmark", tone: .success)
                    .accessibilityIdentifier("sample-works")
            }
        }
        .card(verticalPadding: isSmall ? 10 : 16)
        .onChange(of: text) { old, new in
            // A dictation arrives in one piece, and typing does not.
            if case .finished = dictation.phase, new.count > old.count + 1 { isConnected = true }
        }
    }
}
