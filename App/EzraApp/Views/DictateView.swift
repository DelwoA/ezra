import EzraIPC
import EzraInference
import SwiftUI

struct DictateView: View {
    let services: AppServices
    let showModels: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize = 52
    @ScaledMetric(relativeTo: .title) private var recordSize = 84

    private var dictation: DictationController { services.dictation }
    private var library: ModelLibrary { services.library }

    var body: some View {
        @Bindable var settings = services.settings
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Mode", selection: $settings.mode) {
                    Text("Prompt").tag(DictationMode.prompt)
                    Text("Dictation").tag(DictationMode.dictation)
                }
                .pickerStyle(.segmented)
                .disabled(dictation.isBusy)
                // At the largest sizes the recording needs the room more.
                if !dictation.isBusy || !textSize.isAccessibilitySize {
                    Text(
                        settings.mode == .prompt
                            ? "Removes \"um\" and \"uh\". Made for AI prompts."
                            : "Keeps your wording as you said it."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                }

                Group {
                    // The transcript scrolls by itself.
                    if textSize.isAccessibilitySize, !isFinished {
                        ScrollView { content.frame(maxWidth: .infinity) }.scrollBounceBehavior(.basedOnSize)
                    } else {
                        content
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if canRecord || dictation.isBusy {
                    controls
                    SessionRow(
                        session: services.session, isOffered: services.settings.sessionTimeout != .off)
                }
            }
            .padding()
            .navigationTitle(services.identity.displayName)
            .navigationBarTitleDisplayMode(.inline)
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

    private var isFinished: Bool { if case .finished = dictation.phase { true } else { false } }
    private var canRecord: Bool { !dictation.needsModel || library.readyModelID != nil }

    @ViewBuilder private var content: some View {
        switch dictation.phase {
        case .recording:
            VStack(spacing: 20) {
                Text(dictation.elapsed, format: .time(pattern: .minuteSecond))
                    .font(.system(size: timeSize, weight: .light, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .accessibilityLabel("Recording time")
                    .accessibilityValue(
                        Text(dictation.elapsed, format: .units(allowed: [.minutes, .seconds])))
                WaveformView(levels: dictation.levels).frame(height: 72)
                // Never claims to listen before the first audio has arrived.
                Text(
                    dictation.elapsed == .zero
                        ? "Starting the microphone" : "Listening. Stops after 5 minutes."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if dictation.request != nil {
                    SwipeBackHint(text: "Swipe right along the bottom edge to go back, and keep speaking.")
                }
            }
        case .transcribing:
            ProgressView("Transcribing on this iPhone")
        case .finished(let result, let reachedLimit):
            VStack {
                ResultView(result: result, reachedLimit: reachedLimit)
                if dictation.request != nil {
                    SwipeBackHint(
                        text:
                            "Swipe right along the bottom edge to go back. Your text is waiting in the keyboard."
                    )
                }
            }
        case .failed where !canRecord:
            idle
        case .failed(let message):
            ContentUnavailableView(
                "Nothing was transcribed", systemImage: "waveform.badge.exclamationmark",
                description: Text(message))
        case .microphoneDenied:
            ContentUnavailableView {
                Label("The microphone is off", systemImage: "mic.slash")
            } description: {
                Text("Allow the microphone in Settings to dictate. Your voice stays on this iPhone.")
            } actions: {
                Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    .buttonStyle(.borderedProminent)
            }
        case .idle:
            idle
        }
    }

    @ViewBuilder private var idle: some View {
        if canRecord {
            ContentUnavailableView(
                "Ready", systemImage: "waveform",
                description: Text("Tap the button and speak. This works without internet."))
        } else {
            switch library.engineState {
            case .preparing(let id):
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Preparing \(library.name(of: id))").font(.headline)
                    Text(
                        library.isAfterUpdate
                            ? "iOS was updated, so the model has to be prepared again. This can take a minute or two. Keep the app open."
                            : "The first time can take a minute or two. Keep the app open."
                    )
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            case .failed(let id, let message):
                chooseModel(title: "\(library.name(of: id)) could not be prepared", message: message)
            case .idle where !library.downloads.isEmpty:
                VStack(spacing: 12) {
                    ProgressView(value: library.downloadFraction).frame(maxWidth: 220)
                    Text("Downloading the speech model").font(.headline)
                    Text("You can leave the app. The download continues.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            case .idle, .ready:
                chooseModel(
                    title: "Choose a speech model",
                    message: String(localized: "Download one to start. After that, dictation works offline."))
            }
        }
    }

    private func chooseModel(title: LocalizedStringKey, message: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "square.stack.3d.up")
        } description: {
            Text(message)
        } actions: {
            Button("Show models", action: showModels).buttonStyle(.borderedProminent)
        }
    }

    /// Larger with larger text, but never so large that it pushes the rest off the screen.
    private var buttonSize: CGFloat { min(recordSize, 112) }

    private var controls: some View {
        VStack(spacing: 12) {
            Button {
                if dictation.phase == .recording { dictation.stop() } else { dictation.start() }
            } label: {
                Image(systemName: dictation.phase == .recording ? "stop.fill" : "mic.fill")
                    .font(.system(size: buttonSize * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: buttonSize, height: buttonSize)
                    .background(dictation.phase == .recording ? Color.red : Color.accentColor, in: .circle)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(dictation.phase == .transcribing)
            .opacity(dictation.phase == .transcribing ? 0.4 : 1)
            .accessibilityLabel(dictation.phase == .recording ? "Stop" : "Record")
            .accessibilityHint(
                dictation.phase == .recording ? "Stops and transcribes the recording" : "Starts recording"
            )
            .accessibilityIdentifier("record")
            // Always there, so that the record button does not move.
            Button("Cancel", role: .cancel) { dictation.cancel() }
                .opacity(dictation.isBusy ? 1 : 0)
                .disabled(!dictation.isBusy)
                .accessibilityHidden(!dictation.isBusy)
        }
    }
}

/// Says whether the microphone is on, and turns it on or off without a dictation.
private struct SessionRow: View {
    let session: SessionController
    let isOffered: Bool

    var body: some View {
        VStack(spacing: 4) {
            if let expiresAt = session.expiresAt {
                AdaptiveRow {
                    Label {
                        if session.isInUse {
                            Text("Microphone on")
                        } else {
                            Text("Microphone ready until \(expiresAt, format: .dateTime.hour().minute())")
                        }
                    } icon: {
                        Image(systemName: "mic.fill").foregroundStyle(.orange)
                    }
                    Button("End session") { session.end(.stopped) }.accessibilityHint(
                        "Turns the microphone off"
                    )
                    .accessibilityIdentifier("end-session")
                }
            } else {
                if let reason { Text(reason).foregroundStyle(.secondary) }
                if isOffered {
                    Button("Keep the microphone ready") { session.start() }
                        .accessibilityIdentifier("start-session")
                }
            }
        }
        .font(.footnote)
        .multilineTextAlignment(.center)
        .frame(minHeight: 44)
        .padding(.top, 8)
    }

    private var reason: LocalizedStringKey? {
        switch session.lastEnd {
        case .interrupted: "The session ended because of a call, another app or a change of the microphone."
        case .needsForeground: "iOS did not allow transcription in the background."
        case .expired, .stopped, nil: nil
        }
    }
}

/// iOS does not let an app send the user back, so this shows the gesture.
private struct SwipeBackHint: View {
    let text: LocalizedStringKey
    @State private var isMoved = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
            Image(systemName: "hand.point.up.left")
                .font(.title2)
                .offset(x: isMoved && !reduceMotion ? 60 : -60)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 1.4).repeatForever(autoreverses: false),
                    value: isMoved
                )
                .accessibilityHidden(true)
        }
        .accessibilityIdentifier("swipe-back")
        .onAppear { isMoved = true }
    }
}

private struct ResultView: View {
    let result: Dictation
    let reachedLimit: Bool
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScrollView {
                Text(result.text)
                    .font(.title3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("transcript")
            }
            .scrollBounceBehavior(.basedOnSize)
            if reachedLimit {
                Label("Stopped at the 5 minute limit.", systemImage: "timer").font(.footnote)
            }
            AdaptiveRow {
                Text(
                    "\(seconds(result.audioDuration)) of speech, ready in \(seconds(result.latency))"
                )
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("latency")
                Spacer()
                Button(isCopied ? "Copied" : "Copy", systemImage: isCopied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = result.text
                    isCopied = true
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.fill.quaternary, in: .rect(cornerRadius: 16))
        .padding(.vertical)
        .onChange(of: result) { isCopied = false }
        .onAppear { AccessibilityNotification.Announcement(result.text).post() }
    }

    private func seconds(_ duration: Duration) -> String {
        duration.formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
    }
}
