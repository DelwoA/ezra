import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Shows that the microphone is on, for how long, and turns it off.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionAttributes.self) { context in
            HStack(spacing: 12) {
                SessionSymbol(context: context)
                    .font(.title3)
                    .frame(width: 40, height: 40)
                    .background(
                        context.isStale ? LiveActivityTheme.raised : LiveActivityTheme.accentSoft, in: .circle
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(appName).font(.caption).foregroundStyle(LiveActivityTheme.muted)
                    SessionTitle(context: context).font(.headline)
                }
                Spacer()
                SessionTime(context: context).font(.title3).frame(maxWidth: 80)
                if !context.isStale { StopButton() }
            }
            .padding()
            .foregroundStyle(LiveActivityTheme.text)
            .activityBackgroundTint(LiveActivityTheme.page)
            .activitySystemActionForegroundColor(LiveActivityTheme.text)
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
            .keylineTint(LiveActivityTheme.accent)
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
            .foregroundStyle(context.isStale ? LiveActivityTheme.muted : LiveActivityTheme.accent)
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
            Text(context.state.isListening ? "Listening" : "Microphone ready")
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
            .foregroundStyle(context.state.isListening ? LiveActivityTheme.accent : LiveActivityTheme.text)
            .accessibilityLabel(context.state.isListening ? "Dictation time" : "Time left")
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: StopSessionIntent()) {
            Label("Stop", systemImage: "stop.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(LiveActivityTheme.onAccent)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(LiveActivityTheme.accent)
        .accessibilityHint("Turns the microphone off")
    }
}
