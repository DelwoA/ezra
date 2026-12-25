import EzraIPC
import SwiftUI
import UIKit

/// What became of a dictation that did not end as usual. Shows nothing while there is none.
struct SavedSoundCard: View {
    let services: AppServices

    private var dictation: DictationController { services.dictation }
    private var library: ModelLibrary { services.library }

    var body: some View {
        if dictation.isRecovery, dictation.isRunning {
            card(Text("Writing what you said…"), detail: Text("Keep the app open until it is done.")) {
                Text(dictation.recovered, format: .percent.precision(.fractionLength(0)))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(EzraTheme.secondary)
                    .accessibilityIdentifier("saved-progress")
                throwAway(dictation.requestId)
            }
        } else if let sound = services.keyboard.savedSound {
            card(Text("\(length(of: sound)) of your dictation is saved"), detail: reason(for: sound)) {
                Button("Get the text") { services.keyboard.getText() }
                    .buttonStyle(.accent)
                    .disabled(!dictation.canRecover)
                    .accessibilityIdentifier("saved-get-text")
                throwAway(sound.requestId)
            }
        } else if let text = services.keyboard.waitingText {
            if EzraFeatureFlags.dictatesInKeyboard {
                // From a version that recorded in the app. The keyboard has dictations of its own and does not see this one.
                card(Text("Your last text is ready"), detail: Text(verbatim: text)) {
                    Button("Copy") { UIPasteboard.general.string = text }
                        .buttonStyle(.accent)
                        .accessibilityIdentifier("saved-copy")
                    ThrowAwayButton { services.keyboard.throwAwayWaitingText() }
                }
            } else {
                card(Text("Your last text is ready"), detail: Text("It waits in the keyboard for one tap.")) {
                    EmptyView()
                }
            }
        }
    }

    private func card(
        _ title: Text, detail: Text, @ViewBuilder buttons: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            title.font(.headline).accessibilityAddTraits(.isHeader).accessibilityIdentifier("saved-title")
            detail.font(.subheadline).foregroundStyle(EzraTheme.secondary)
            AdaptiveRow(content: buttons)
        }
        .card()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func throwAway(_ requestId: UUID?) -> some View {
        if let requestId { ThrowAwayButton { services.keyboard.throwAway(requestId) } }
    }

    private func reason(for sound: SavedSound) -> Text {
        if !dictation.canRecover {
            guard case .preparing = library.engineState else {
                return Text("It becomes text once there is a speech model.")
            }
            return library.isAfterUpdate
                ? Text(
                    "First iOS prepares the model again, because of an update. Keep the app open for a minute or two."
                )
                : Text("First iOS prepares the model. Keep the app open until the text is there.")
        }
        if dictation.requestId == sound.requestId {
            switch dictation.phase {
            case .failed(let message): return Text(message)
            // The model works, so it is the text that could not be written.
            case .finished: return Text(UserMessage.noRoomForText)
            case .idle, .recording, .transcribing, .modelMissing, .microphoneDenied: break
            }
        }
        return Text(
            "The app did not get to the end of the text. The recording is kept for one day at most, and the app deletes it the next time it runs after that."
        )
    }

    private func length(of sound: SavedSound) -> String {
        Duration.seconds(sound.duration).formatted(.time(pattern: .minuteSecond))
    }
}

/// Nothing brings a dictation back after this, so it takes two taps.
struct ThrowAwayButton: View {
    let action: () -> Void
    @State private var isAsking = false

    var body: some View {
        Button(isAsking ? "Tap again to throw it away" : "Throw away", role: .destructive) {
            guard isAsking else {
                isAsking = true
                return AccessibilityNotification.Announcement(String(localized: "Tap again to throw it away"))
                    .post()
            }
            action()
        }
        .buttonStyle(.quiet)
        .accessibilityIdentifier("throw-away")
        .task(id: isAsking) {
            guard isAsking else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            isAsking = false
        }
    }
}
