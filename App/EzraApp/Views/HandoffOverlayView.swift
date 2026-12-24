import EzraAudio
import EzraInference
import SwiftUI

/// What the user sees when the keyboard had to open the app: the microphone is on, now go back.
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
        case finished(Recording.End)
        case noModel
        case preparingModel(String)
        /// The dictation came too early, and the next one will work.
        case modelReady
        case microphoneDenied
        case failed(String)
    }

    private var stage: Stage {
        switch dictation.phase {
        case .idle: .arming
        case .recording: dictation.elapsed > .zero ? .armed : .arming
        case .transcribing: .transcribing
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
            Button(dictation.isRunning ? "Cancel" : "Close", systemImage: "xmark") {
                services.keyboard.closeHandoff()
            }
            .buttonStyle(CloseButtonStyle())
            .accessibilityHint("Throws the recording away", isEnabled: dictation.isRunning)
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
            case .failed, .microphoneDenied, .noModel: .error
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
                if let detail {
                    detail.font(.subheadline).foregroundStyle(EzraTheme.secondary)
                        .accessibilityIdentifier("handoff-detail")
                }
            }
            .multilineTextAlignment(.center)
            if stage == .armed, services.settings.sessionTimeout != .off { sessionPill }
            action
        }
        .padding(.horizontal, 8)
    }

    private var sessionPill: some View {
        HStack(spacing: 12) {
            Text("Staying ready for \(Text(services.settings.sessionTimeout.title))")
                .foregroundStyle(EzraTheme.secondary)
            Button("Stop") {
                services.keyboard.closeHandoff()
                services.session.end(.stopped)
            }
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
        case .arming, .transcribing, .noModel, .preparingModel, .microphoneDenied, .failed: false
        }
    }

    private var isWorking: Bool {
        switch stage {
        case .arming, .transcribing, .preparingModel: true
        default: false
        }
    }

    private var symbol: String {
        switch stage {
        case .arming, .armed: "mic.fill"
        case .transcribing: "waveform"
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
        case .finished: "Your text is ready"
        case .noModel: "No speech model yet"
        case .preparingModel(let name): "Preparing \(name)"
        case .modelReady: "The model is ready"
        case .microphoneDenied: "The microphone is off"
        case .failed: "Nothing was transcribed"
        }
    }

    private var detail: Text? {
        switch stage {
        case .arming, .transcribing: nil
        case .armed: Text("Ready to dictate. Return to your app.")
        case .finished(.stopped): Text("Return to your app to insert it.")
        case .finished(.limit):
            Text("Stopped at the 5 minute limit. Return to your app to insert the text.")
        case .finished(.cutOff):
            Text("The recording stopped early. Return to your app to insert the text.")
        case .noModel: Text("Dictation needs one. It is downloaded once and then works offline.")
        case .preparingModel:
            library.isAfterUpdate
                ? Text("iOS does this again after an update. Keep the app open for a minute or two.")
                : Text("Keep the app open until it is ready. iOS does this once for each model.")
        case .modelReady: Text("Return to your app and tap the microphone again.")
        case .microphoneDenied:
            Text("Allow the microphone in Settings to dictate. Your voice stays on this iPhone.")
        case .failed(let message): Text(message)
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
