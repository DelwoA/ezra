import SwiftUI

/// What the user sees when the keyboard had to open the app: the microphone is on, now go back.
///
/// It has the same three parts as the keyboard's listening sheet: cancel, done, and the waveform.
struct HandoffView: View {
    let services: AppServices
    let showModels: () -> Void
    @Environment(\.openURL) private var openURL

    private var dictation: DictationController { services.dictation }

    private struct Message {
        let title: LocalizedStringResource
        var detail: Text?
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(dictation.isRunning ? "Cancel" : "Close", systemImage: "xmark") {
                    services.keyboard.closeHandoff()
                }
                .buttonStyle(CircleButtonStyle(fill: EzraTheme.raised, symbol: EzraTheme.text))
                .accessibilityHint("Throws the recording away", isEnabled: dictation.isRunning)
                .accessibilityIdentifier("handoff-close")
                Spacer()
                if dictation.phase == .recording {
                    Button("Done", systemImage: "checkmark") { dictation.stop() }
                        .buttonStyle(CircleButtonStyle(fill: EzraTheme.accent, symbol: EzraTheme.onAccent))
                        .accessibilityHint("Stops and transcribes the recording")
                        .accessibilityIdentifier("handoff-done")
                }
            }
            GeometryReader { space in
                ScrollView {
                    middle.frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding()
        .background(EzraTheme.page)
        .accessibilityAddTraits(.isModal)
        .onChange(of: message.title, initial: true) { _, title in
            AccessibilityNotification.Announcement(String(localized: title)).post()
        }
        .sensoryFeedback(trigger: dictation.phase) { old, new in
            guard services.settings.hapticsEnabled else { return nil }
            return switch (old, new) {
            case (_, .recording): .impact(weight: .medium)
            case (.recording, .transcribing): .impact(flexibility: .rigid)
            case (.transcribing, .finished): .success
            case (_, .failed), (_, .microphoneDenied): .error
            default: nil
            }
        }
    }

    private var middle: some View {
        VStack(spacing: 20) {
            indicator.frame(height: 72)
            VStack(spacing: 8) {
                Text(message.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("handoff-title")
                if let detail = message.detail {
                    detail.font(.body).foregroundStyle(EzraTheme.secondary).accessibilityIdentifier(
                        "handoff-detail")
                }
            }
            .multilineTextAlignment(.center)
            if showsSwipe { SwipeBackHint() }
            action
        }
        .padding(.horizontal)
    }

    /// Never claims to listen before the first audio has arrived.
    private var isListening: Bool { dictation.phase == .recording && dictation.elapsed > .zero }

    private var showsSwipe: Bool {
        switch dictation.phase {
        case .recording: isListening
        case .finished: true
        case .idle, .transcribing, .failed, .microphoneDenied: false
        }
    }

    @ViewBuilder private var indicator: some View {
        switch dictation.phase {
        case .idle, .recording: WaveformView(levels: dictation.levels).frame(maxWidth: 260)
        case .transcribing: ProgressView().controlSize(.large)
        case .finished: symbol("text.badge.checkmark")
        case .failed: symbol("waveform.badge.exclamationmark")
        case .microphoneDenied: symbol("mic.slash")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 44)).foregroundStyle(EzraTheme.accent)
            .accessibilityHidden(true)
    }

    private var message: Message {
        switch dictation.phase {
        case .recording where isListening:
            Message(title: "Listening ready", detail: Text("Swipe back to your app to dictate."))
        case .idle, .recording:
            Message(title: "Starting the microphone")
        case .transcribing:
            Message(title: "Transcribing on this iPhone")
        case .finished(let reachedLimit):
            Message(
                title: "Your text is ready",
                detail: reachedLimit
                    ? Text("Stopped at the 5 minute limit. Swipe back to insert the text.")
                    : Text("Swipe back to your app to insert it."))
        case .failed(let message):
            Message(title: "Nothing was transcribed", detail: Text(message))
        case .microphoneDenied:
            Message(
                title: "The microphone is off",
                detail: Text(
                    "Allow the microphone in Settings to dictate. Your voice stays on this iPhone."))
        }
    }

    @ViewBuilder private var action: some View {
        switch dictation.phase {
        case .failed where dictation.needsModel && !services.library.hasUsableModel:
            Button("Show models", action: showModels)
                .buttonStyle(.accent)
                .accessibilityIdentifier("handoff-models")
        case .microphoneDenied:
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                .buttonStyle(.accent)
        default: EmptyView()
        }
    }
}

private struct CircleButtonStyle: ButtonStyle {
    let fill: Color
    let symbol: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(symbol)
            .frame(width: 52, height: 52)
            .background(fill, in: .circle)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// iOS does not let an app send the user back, so this shows the gesture.
private struct SwipeBackHint: View {
    @State private var isMoved = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "hand.point.up.left")
                .font(.title)
                .foregroundStyle(EzraTheme.accent)
                .offset(x: isMoved && !reduceMotion ? 60 : -60)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 1.4).repeatForever(autoreverses: false),
                    value: isMoved
                )
                .accessibilityHidden(true)
            Text("Swipe right along the bottom edge.")
                .font(.footnote)
                .foregroundStyle(EzraTheme.muted)
                .multilineTextAlignment(.center)
        }
        .accessibilityIdentifier("swipe-back")
        .onAppear { isMoved = true }
    }
}
