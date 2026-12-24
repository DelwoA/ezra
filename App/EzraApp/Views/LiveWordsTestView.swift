import SwiftUI

/// Measures whether this iPhone is fast enough to show words while the user speaks, before anything shows them.
struct LiveWordsTestView: View {
    @Bindable var test: LiveWordsTest

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    "Shows whether this iPhone is fast enough to show words while you speak. Only times and other numbers appear here, never what you said."
                )
                .font(.footnote)
                .foregroundStyle(EzraTheme.muted)
                .padding(.horizontal, 4)
                drafts
                if test.report.entries.isEmpty {
                    Note("Dictate with the keyboard, then come back here.", "waveform", .neutral)
                        .padding(.horizontal, 4)
                } else {
                    ReportCard(
                        title: "Last dictations", report: test.report.text, identifier: "live-words-report")
                }
            }
            .padding(16)
        }
        .endsAboveTabBar()
        .background(EzraTheme.page)
        .navigationTitle("Live words test")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var drafts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Draft while I speak", isOn: $test.draftsWhileSpeaking)
                .accessibilityIdentifier("draft-while-speaking")
            Text(
                "While you dictate, the speech model also works on what you have said so far, again and again. The drafts are thrown away, and your text stays the same. This uses more battery, and it is off again each time the app starts."
            )
            .font(.footnote)
            .foregroundStyle(EzraTheme.muted)
        }
        .card()
    }
}
