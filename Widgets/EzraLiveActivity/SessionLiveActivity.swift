import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Shows that the microphone is on, for how long, and turns it off.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionAttributes.self) { context in
            HStack(spacing: 12) {
                SessionBadge(context: context)
                SessionTitle(context: context)
                Spacer(minLength: 0)
                SessionTime(context: context).font(.sessionTime).frame(maxWidth: 80)
                if !context.isStale { StopButton() }
            }
            .padding(16)
            .foregroundStyle(LiveActivityTheme.text)
            .activityBackgroundTint(LiveActivityTheme.panel)
            .activitySystemActionForegroundColor(LiveActivityTheme.text)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { SessionBadge(context: context) }
                DynamicIslandExpandedRegion(.center) {
                    SessionTitle(context: context).frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SessionTime(context: context).font(.sessionTime).frame(maxWidth: 80, maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale {
                        HStack(spacing: 12) {
                            SessionProgress(context: context)
                            StopButton()
                        }
                    }
                }
            } compactLeading: {
                SessionSymbol(context: context)
            } compactTrailing: {
                SessionTime(context: context).font(.footnote.weight(.semibold)).frame(maxWidth: 48)
            } minimal: {
                SessionSymbol(context: context)
            }
            .keylineTint(LiveActivityTheme.accent)
        }
    }
}

private typealias Context = ActivityViewContext<SessionAttributes>

extension Context {
    fileprivate var isListening: Bool { !isStale && state.isListening }
}

extension Font {
    fileprivate static let sessionTime = Font.system(size: 18, weight: .semibold, design: .monospaced)
}

private struct SessionSymbol: View {
    let context: Context

    var body: some View {
        Image(systemName: context.isStale ? "mic.slash" : context.isListening ? "waveform" : "mic.fill")
            .foregroundStyle(
                context.isStale
                    ? LiveActivityTheme.muted
                    : context.isListening ? LiveActivityTheme.glow : LiveActivityTheme.accent
            )
            .accessibilityLabel(context.isStale ? "Microphone off" : "Microphone on")
    }
}

private struct SessionBadge: View {
    let context: Context

    var body: some View {
        SessionSymbol(context: context)
            .font(.system(size: 18, weight: .medium))
            .frame(width: 40, height: 40)
            .background(
                context.isStale
                    ? LiveActivityTheme.card
                    : context.isListening ? LiveActivityTheme.glowSoft : LiveActivityTheme.accentSoft,
                in: .circle)
    }
}

private struct SessionTitle: View {
    let context: Context

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(appName).font(.caption.weight(.medium)).foregroundStyle(LiveActivityTheme.muted)
            Group {
                // The app could not say that the session ended, for example because iOS closed it.
                if context.isStale {
                    Text("Session ended")
                } else {
                    Text(context.state.isListening ? "Listening…" : "Mic ready")
                }
            }
            .font(.callout.weight(.semibold))
            .lineLimit(1)
        }
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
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

/// What is left of the session. During a dictation nothing runs out.
private struct SessionProgress: View {
    let context: Context

    var body: some View {
        if !context.isListening, context.state.since < context.state.endsAt {
            ProgressView(
                timerInterval: context.state.since...context.state.endsAt, countsDown: true,
                label: { EmptyView() }, currentValueLabel: { EmptyView() }
            )
            .progressViewStyle(.linear)
            .tint(LiveActivityTheme.accent)
            // The time beside it says the same.
            .accessibilityHidden(true)
        } else {
            Spacer()
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: StopSessionIntent()) {
            Label("Stop", systemImage: "stop.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(LiveActivityTheme.stop)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(LiveActivityTheme.stopSoft, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Turns the microphone off")
    }
}
