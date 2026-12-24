import SwiftUI

/// Shows whether this iPhone is fast enough for live words, and what they cost.
struct LiveWordsTestView: View {
    let test: LiveWordsTest

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    "Shows whether this iPhone is fast enough to show words while you speak. Only times and other numbers appear here, never what you said."
                )
                .font(.footnote)
                .foregroundStyle(EzraTheme.muted)
                .padding(.horizontal, 4)
                if test.report.entries.isEmpty {
                    Note("Dictate with the keyboard, then come back here.", "waveform", .neutral)
                        .padding(.horizontal, 4)
                } else {
                    ReportCard(
                        title: "Last dictations", report: test.report.text, identifier: "live-words-report")
                }
                if let cost = test.beforeThisStart {
                    ReportCard(
                        title: "Before the app was opened", report: cost.text,
                        identifier: "live-words-before-this-start")
                }
            }
            .padding(16)
        }
        .endsAboveTabBar()
        .background(EzraTheme.page)
        .navigationTitle("Live words test")
        .navigationBarTitleDisplayMode(.inline)
    }
}
