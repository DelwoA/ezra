import EzraAudio
import EzraInference
import SwiftUI

/// What the user sees when the keyboard had to open the app: the microphone is on, now go back. Or the text of a saved
/// recording is being written.
struct HandoffOverlayView: View {
    let services: AppServices
    let showModels: () -> Void
    @Environment(\.openURL) private var openURL

    private var dictation: DictationController { services.dictation }
    private var library: ModelLibrary { services.library }

    private enum Stage: Equatable {
        case arming
        /// The first audio has arrived. Never claims this before.
        case armed
        case transcribing
        /// The text of a saved recording.
        case writing
        case finished(Recording.End)
        case noModel
        case preparingModel(String)
        /// The dictation came too early, and the next one will work.
        case modelReady
        case microphoneDenied
        case failed(String)
        /// There is no text yet, and its recording is still there. Says why.
        case saved(String)
    }

    private var stage: Stage {
        guard isSaved else { return usualStage }
        return switch dictation.phase {
        // The model works, so it is the text that could not be written.
        case .finished: .saved(UserMessage.noRoomForText)
        case .failed(let message): .saved(message)
        case .modelMissing where library.hasUsableModel: .saved(String(localized: "The model is ready."))
        case .idle, .recording, .transcribing, .modelMissing, .microphoneDenied: usualStage
        }
    }

    /// The recording of this dictation still needs its text, and nobody is working on it.
    private var isSaved: Bool {
        guard let id = dictation.requestId else { return false }
        return services.keyboard.savedSound?.requestId == id
    }

    private var usualStage: Stage {
        switch dictation.phase {
        case .idle: .arming
        case .recording: dictation.elapsed > .zero ? .armed : .arming
        case .transcribing: dictation.isRecovery ? .writing : .transcribing
        case .finished(let end): .finished(end)
        case .modelMissing:
            if library.hasUsableModel {
                .modelReady
            } else if case .preparing(let id) = library.engineState {
                .preparingModel(library.name(of: id))
            } else {
                .noModel
            }
        case .microphoneDenied: .microphoneDenied
        case .failed(let message): .failed(message)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button("Close", systemImage: "xmark") { services.keyboard.closeHandoff() }
                .buttonStyle(CloseButtonStyle())
                .accessibilityHint("Your dictation goes on", isEnabled: dictation.isRunning)
                .accessibilityIdentifier("handoff-close")
                .frame(maxWidth: .infinity, alignment: .trailing)
            GeometryReader { space in
                ScrollView {
                    middle.frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            if showsWayBack { WayBackHint().padding(.bottom, 16) }
        }
        .padding(16)
        .background(EzraTheme.page)
        .foregroundStyle(EzraTheme.text)
        .tint(EzraTheme.accent)
        .onChange(of: stage, initial: true) {
            AccessibilityNotification.Announcement(String(localized: title)).post()
        }
        .sensoryFeedback(trigger: stage) { old, new in
            guard services.settings.hapticsEnabled else { return nil }
            return switch new {
            case .armed: .impact(weight: .medium)
            case .transcribing where old == .armed: .impact(flexibility: .rigid)
            case .finished, .modelReady: .success
            case .failed, .saved, .microphoneDenied, .noModel: .error
            default: nil
            }
        }
    }

    private var middle: some View {
        VStack(spacing: 20) {
            StageSymbol(symbol: symbol, tone: tone, isWorking: isWorking, isArmed: stage == .armed)
                // A new view for each step, so that the ring runs once for each time the microphone starts.
                .id(symbol)
            VStack(spacing: 8) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("handoff-title")
                if stage == .writing {
                    // Not in the title, which VoiceOver reads out at each change.
                    Text(dictation.recovered, format: .percent.precision(.fractionLength(0)))
                        .font(.title3.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(EzraTheme.secondary)
                        .accessibilityIdentifier("handoff-progress")
                }
                if let detail {
                    detail.font(.subheadline).foregroundStyle(EzraTheme.secondary)
                        .accessibilityIdentifier("handoff-detail")
                }
            }
            .multilineTextAlignment(.center)
            if stage == .armed, services.settings.sessionTimeout != .off { sessionPill }
            action
            if canThrowAway, let id = dictation.requestId {
                ThrowAwayButton { services.keyboard.throwAway(id) }
            }
        }
        .padding(.horizontal, 8)
    }

    /// Not while the microphone still starts: there is nothing to throw away.
    private var canThrowAway: Bool {
        switch stage {
        case .armed, .transcribing, .writing, .saved: true
        case .noModel, .preparingModel: isSaved
        case .arming, .finished, .modelReady, .microphoneDenied, .failed: false
        }
    }

    private var sessionPill: some View {
        HStack(spacing: 12) {
            Text("Staying ready for \(Text(services.settings.sessionTimeout.title))")
                .foregroundStyle(EzraTheme.secondary)
            // What was said until now becomes a text.
            Button("Stop") { services.session.end(.stopped) }
                .fontWeight(.semibold)
                .foregroundStyle(EzraTheme.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityHint("Turns the microphone off")
                .accessibilityIdentifier("handoff-stop")
        }
        .font(.footnote)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .background(EzraTheme.card, in: .capsule)
    }

    /// Only once going back is the right thing to do.
    private var showsWayBack: Bool {
        switch stage {
        case .armed, .finished, .modelReady: true
        // Without a session, iOS soon pauses an app that is not on the screen.
        case .writing: services.session.expiresAt != nil
        case .arming, .transcribing, .noModel, .preparingModel, .microphoneDenied, .failed, .saved: false
        }
    }

    private var isWorking: Bool {
        switch stage {
        case .arming, .transcribing, .writing, .preparingModel: true
        default: false
        }
    }

    private var symbol: String {
        switch stage {
        case .arming, .armed: "mic.fill"
        case .transcribing, .writing, .saved: "waveform"
        case .finished: "text.badge.checkmark"
        case .noModel, .preparingModel, .modelReady: "square.stack.3d.up"
        case .microphoneDenied: "mic.slash"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var tone: Tone {
        switch stage {
        case .microphoneDenied, .failed: .error
        default: .accent
        }
    }

    private var title: LocalizedStringResource {
        switch stage {
        case .arming: "Starting the microphone"
        case .armed: "Mic armed"
        case .transcribing: "Transcribing on this iPhone"
        case .writing: "Writing what you said…"
        case .finished: "Your text is ready"
        case .noModel: "No speech model yet"
        case .preparingModel(let name): "Preparing \(name)"
        case .modelReady: "The model is ready"
        case .microphoneDenied: "The microphone is off"
        case .failed: "Nothing was transcribed"
        case .saved: "What you said is saved"
        }
    }

    private var detail: Text? {
        switch stage {
        case .arming, .transcribing: nil
        case .writing:
            showsWayBack
                ? Text("You can go back. The text follows.")
                : Text("Keep the app open until it is done.")
        case .armed: Text("Ready to dictate. Return to your app.")
        case .finished(.stopped): Text("Return to your app to insert it.")
        case .finished(.limit):
            Text("Stopped at the 5 minute limit. Return to your app to insert the text.")
        case .finished(.cutOff):
            Text("The recording stopped early. Return to your app to insert the text.")
        case .noModel where isSaved:
            Text("What you said is saved. It becomes text once there is a speech model.")
        case .noModel: Text("Dictation needs one. It is downloaded once and then works offline.")
        case .preparingModel where isSaved:
            library.isAfterUpdate
                ? Text(
                    "What you said is saved. First iOS prepares the model again, because of an update. Keep the app open for a minute or two."
                )
                : Text(
                    "What you said is saved. First iOS prepares the model. Keep the app open until the text is there."
                )
        case .preparingModel:
            library.isAfterUpdate
                ? Text("iOS does this again after an update. Keep the app open for a minute or two.")
                : Text("Keep the app open until it is ready. iOS does this once for each model.")
        case .modelReady: Text("Return to your app and tap the microphone again.")
        case .microphoneDenied:
            Text("Allow the microphone in Settings to dictate. Your voice stays on this iPhone.")
        case .failed(let message), .saved(let message): Text(message)
        }
    }

    @ViewBuilder private var action: some View {
        switch stage {
        case .noModel:
            Button("Download a speech model", action: showModels)
                .buttonStyle(.accent)
                .accessibilityIdentifier("handoff-models")
        case .microphoneDenied:
            Button("Open Settings") { openURL(.appSettings) }
                .buttonStyle(.accent)
        case .saved:
            Button("Get the text") { services.keyboard.getText() }
                .buttonStyle(.accent)
                .disabled(!dictation.canRecover)
                .accessibilityIdentifier("handoff-get-text")
        default: EmptyView()
        }
    }
}

/// The circle in the middle: an arc that turns while something starts, and a ring that grows once when the
/// microphone is on.
private struct StageSymbol: View {
    let symbol: String
    let tone: Tone
    let isWorking: Bool
    let isArmed: Bool
    @State private var isTurning = false
    @State private var hasPulsed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 28, weight: .medium))
            .foregroundStyle(isWorking ? EzraTheme.muted : tone.color)
            .frame(width: 72, height: 72)
            .background(isWorking ? .clear : tone.soft, in: .circle)
            .overlay { ring }
            .overlay(alignment: .bottomTrailing) {
                if isArmed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(EzraTheme.page, Tone.success.color)
                        .background(EzraTheme.page, in: .circle.inset(by: -2))
                }
            }
            .background {
                if isArmed, !reduceMotion {
                    Circle().stroke(EzraTheme.accent, lineWidth: 3)
                        .scaleEffect(hasPulsed ? 1.4 : 0.85)
                        .opacity(hasPulsed ? 0 : 0.6)
                        .animation(.easeOut(duration: 0.6), value: hasPulsed)
                        .onAppear { hasPulsed = true }
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var ring: some View {
        if isWorking {
            Circle().stroke(EzraTheme.raised, lineWidth: 3)
            Circle().trim(from: 0, to: 0.28)
                .stroke(EzraTheme.accent, style: .init(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(isTurning ? 360 : 0))
                .animation(
                    reduceMotion ? nil : .linear(duration: 0.9).repeatForever(autoreverses: false),
                    value: isTurning
                )
                .onAppear { isTurning = true }
        } else {
            Circle().strokeBorder(tone.color, lineWidth: 2)
        }
    }
}

private struct CloseButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(EzraTheme.text)
            .frame(width: 36, height: 36)
            .background(EzraTheme.card, in: .circle)
            .overlay { Circle().strokeBorder(EzraTheme.hairline) }
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// iOS does not let an app send the user back, so this says how.
private struct WayBackHint: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "chevron.right.2")
                .foregroundStyle(EzraTheme.accent)
                // Moves instead of blinking, so that it always has its full colour.
                .symbolEffect(
                    .wiggle.right, options: .repeat(.periodic(delay: 1)), isActive: !reduceMotion
                )
                .accessibilityHidden(true)
            Text("Swipe right on the bottom bar, or tap Back at the top")
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(EzraTheme.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(EzraTheme.card, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("way-back")
    }
}
