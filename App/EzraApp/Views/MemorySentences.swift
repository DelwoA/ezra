import EzraFormatting
import EzraMemory
import SwiftUI

/// The summary: sentences about how the user writes. Each learned word in them is a button that opens it.
struct MemorySentences: View {
    let summary: MemorySummary
    let open: (MemoryItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            mixture.accessibilityIdentifier("memory-mixture")
            ForEach(summary.sentences) { sentence in
                SentenceView(pieces: sentence.pieces(), open: open)
            }
        }
        .font(.title3)
    }

    @ViewBuilder private var mixture: some View {
        switch summary.mixture {
        case .english: Text("You write in English.")
        case .oneIn(let count):
            Text(
                "You write mostly in English. About one word in \(count) is a name or from another language.")
        case .mostlyOther: Text("Most of your words are names or from another language.")
        case nil: EmptyView()
        }
    }
}

private struct SentenceView: View {
    let pieces: [MemorySummary.Sentence.Piece]
    let open: (MemoryItem) -> Void
    /// Between two words. Each brings its own, so that it is a part of what a finger can hit.
    @ScaledMetric(relativeTo: .title3) private var space = 5

    /// The words up to the first entry. VoiceOver reads them as one, and then goes from entry to entry.
    private var beginning: String {
        pieces.prefix { if case .plain = $0 { true } else { false } }.map {
            if case .plain(let word) = $0 { word } else { "" }
        }.joined(separator: " ")
    }

    var body: some View {
        SentenceLayout(space: space) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
                switch piece {
                case .plain(let word):
                    Text(word).padding(.trailing, space)
                        .accessibilityLabel(beginning).accessibilityHidden(index > 0)
                case .item(let item, let before, let after):
                    Button {
                        open(item)
                    } label: {
                        Text(Self.text(of: item, before: before, after: after))
                            .padding(.trailing, space)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Self.name(of: item))
                    .accessibilityHint("Opens it, to change or forget it")
                    .accessibilityIdentifier("memory-word-\(Self.name(of: item))")
                }
            }
        }
    }

    private static func name(of item: MemoryItem) -> String {
        [item.text, item.emoji].compactMap(\.self).joined(separator: " ")
    }

    private static func text(of item: MemoryItem, before: String, after: String) -> AttributedString {
        var word = AttributedString(item.text)
        word.swiftUI.underlineStyle = Text.LineStyle(color: EzraTheme.accent)
        return AttributedString(before) + word
            + AttributedString((item.emoji.map { " \($0)" } ?? "") + after)
    }
}

/// Puts words beside each other like a text, line by line, on one baseline.
private struct SentenceLayout: Layout {
    /// What each word has behind it. At the end of a line it needs no room.
    let space: CGFloat

    private struct Line {
        var places: [(index: Int, x: CGFloat, size: CGSize, ascent: CGFloat)] = []
        var width: CGFloat = 0
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var height: CGFloat { ascent + descent }
    }

    private func lines(of subviews: Subviews, in width: CGFloat) -> [Line] {
        var lines = [Line()]
        // A phrase that is wider than the whole line breaks inside.
        let most = ProposedViewSize(width: width, height: nil)
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(most)
            let ascent = subview.dimensions(in: most)[VerticalAlignment.firstTextBaseline]
            var x = lines[lines.count - 1].width
            if x > 0, x + size.width - space > width {
                lines.append(Line())
                x = 0
            }
            var line = lines.removeLast()
            line.places.append((index, x, size, ascent))
            line.width = x + size.width
            line.ascent = max(line.ascent, ascent)
            line.descent = max(line.descent, size.height - ascent)
            lines.append(line)
        }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(of: subviews, in: proposal.width ?? .infinity)
        return CGSize(
            width: proposal.width ?? lines.map(\.width).max() ?? 0, height: lines.map(\.height).reduce(0, +))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var y = bounds.minY
        for line in lines(of: subviews, in: bounds.width) {
            for place in line.places {
                subviews[place.index].place(
                    at: CGPoint(x: bounds.minX + place.x, y: y + line.ascent - place.ascent),
                    proposal: ProposedViewSize(width: bounds.width, height: nil))
            }
            y += line.height
        }
    }
}
