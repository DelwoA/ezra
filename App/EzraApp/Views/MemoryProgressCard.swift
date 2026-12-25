import Charts
import EzraMemory
import SwiftUI

/// Whether the keyboard gets better at guessing: one bar for each 1,000 finished words. There is no date, because the
/// files have none.
struct MemoryProgressCard: View {
    let progress: MemoryProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch progress {
            case .tooEarly(nil):
                Text("Here you will see how often the keyboard offers the word you want.")
                caption("It needs 2,000 words from you first.")
            case .tooEarly(let share?):
                Text("The word you wanted was offered in \(share) of 100 cases.")
                caption("After 1,000 more words you will see whether it gets better.")
            case .blocks(let shares):
                Text(
                    "The word you wanted was offered in \(shares.last ?? 0) of 100 cases. At first it was \(shares.first ?? 0)."
                )
                chart(of: shares)
                caption("Each bar stands for 1,000 words, and the last one is on the right.")
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory-progress")
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.footnote).foregroundStyle(EzraTheme.muted)
    }

    private func chart(of shares: [Int]) -> some View {
        Chart(Array(shares.enumerated()), id: \.offset) { index, share in
            let isLast = index == shares.count - 1
            BarMark(x: .value("Block", String(index)), y: .value("Offered", share))
                .foregroundStyle(isLast ? EzraTheme.accent : EzraTheme.track)
                .cornerRadius(4)
                .annotation(position: .top, spacing: 2) {
                    if isLast || index == 0 {
                        Text(share, format: .number)
                            .font(.caption2.weight(.semibold)).foregroundStyle(EzraTheme.secondary)
                    }
                }
        }
        // From zero, so that the bars show no more than there is.
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 96)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Chart")
        .accessibilityValue(
            "Cases out of 100 in which the word was offered, from the first 1,000 words to the last: \(shares.map(String.init).formatted(.list(type: .and)))"
        )
    }
}
