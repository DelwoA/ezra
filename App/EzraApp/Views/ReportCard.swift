import SwiftUI

/// What a test measured, with a button to copy it, so that it can be sent to the people who build the app.
struct ReportCard: View {
    let title: LocalizedStringKey
    let report: String
    let identifier: String
    @State private var hasCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                Text(title).font(.headline)
                Spacer(minLength: 8)
                Button(
                    hasCopied ? "Copied" : "Copy result",
                    systemImage: hasCopied ? "checkmark" : "doc.on.doc"
                ) {
                    UIPasteboard.general.string = report
                    hasCopied = true
                }
                .buttonStyle(.quiet)
            }
            Text(verbatim: report)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .accessibilityIdentifier(identifier)
        }
        .card()
        .onChange(of: report) { hasCopied = false }
    }
}
