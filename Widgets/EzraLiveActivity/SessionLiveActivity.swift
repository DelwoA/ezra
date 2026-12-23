import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Shows that the microphone is on, for how long, and turns it off.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionAttributes.self) { context in
            HStack(spacing: 12) {
                SessionSymbol(context: context).font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appName).font(.caption).foregroundStyle(.secondary)
                    SessionTitle(context: context).font(.headline)
                }
                Spacer()
                SessionTime(context: context).font(.title3).frame(maxWidth: 80)
                if !context.isStale { StopButton() }
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { SessionSymbol(context: context).font(.title2) }
                DynamicIslandExpandedRegion(.center) { SessionTitle(context: context).font(.headline) }
                DynamicIslandExpandedRegion(.trailing) { SessionTime(context: context).frame(maxWidth: 60) }
                DynamicIslandExpandedRegion(.bottom) { if !context.isStale { StopButton() } }
            } compactLeading: {
                SessionSymbol(context: context)
            } compactTrailing: {
                SessionTime(context: context).frame(maxWidth: 48)
            } minimal: {
                SessionSymbol(context: context)
            }
        }
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
    }
}

private typealias Context = ActivityViewContext<SessionAttributes>

private struct SessionSymbol: View {
    let context: Context

    var body: some View {
        Image(systemName: context.isStale ? "mic.slash" : context.state.isListening ? "waveform" : "mic.fill")
            .foregroundStyle(context.isStale ? Color.secondary : context.state.isListening ? .red : .orange)
            .accessibilityLabel(context.isStale ? "Microphone off" : "Microphone on")
    }
}

private struct SessionTitle: View {
    let context: Context

    var body: some View {
        // The app could not say that the session ended, for example because iOS closed it.
        if context.isStale {
            Text("Session ended")
        } else {
            Text(context.state.isListening ? "Dictating" : "Microphone ready")
        }
    }
}

/// Counts down to the end of the session, and up during a dictation.
private struct SessionTime: View {
    let context: Context

    var body: some View {
        if !context.isStale, context.state.since < context.state.endsAt {
            Text(
                timerInterval: context.state.since...context.state.endsAt,
                countsDown: !context.state.isListening
            )
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(context.state.isListening ? "Dictation time" : "Time left")
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: StopSessionIntent()) { Label("Stop", systemImage: "stop.fill") }
            .tint(.red)
            .accessibilityHint("Turns the microphone off")
    }
}
