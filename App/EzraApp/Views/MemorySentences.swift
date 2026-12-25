import EzraFormatting
import EzraMemory
import SwiftUI

/// The summary: sentences about how the user writes. Each learned word in them is a button that opens it.
struct MemorySentences: View {
    let summary: MemorySummary
    let open: (MemoryItem) -> Void
    /// Between two lines, everywhere in the summary. It is wide, because each line is as high as the buttons in it.
    @ScaledMetric(relativeTo: .title3) private var lineSpacing = 14

    var body: some View {
        // The words bring half of the space above and below each line, so that it belongs to what a finger can hit.
        VStack(alignment: .leading, spacing: 8) {
            mixture.lineSpacing(lineSpacing).padding(.vertical, lineSpacing / 2)
                .accessibilityIdentifier("memory-mixture")
            ForEach(summary.sentences) { sentence in
                SentenceView(pieces: sentence.pieces(), lineSpacing: lineSpacing, open: open)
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
    let lineSpacing: CGFloat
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
        SentenceLayout(space: space, lineSpacing: lineSpacing) {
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
                            .lineSpacing(lineSpacing)
                            .padding(.trailing, space)
                            // As large as the layout wants the button to be.
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .word)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .layoutValue(key: IsButton.self, value: true)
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

nonisolated private struct IsButton: LayoutValueKey {
    static let defaultValue = false
    static let leastWidth: CGFloat = 44
}

extension Alignment {
    /// A short word stands in the middle of its button, and everything else at the left, also if it breaks into lines.
    fileprivate static let word = Alignment(horizontal: HorizontalAlignment(Word.self), vertical: .center)

    nonisolated private enum Word: AlignmentID {
        static func defaultValue(in size: ViewDimensions) -> CGFloat {
            min(size.width, IsButton.leastWidth) / 2
        }
    }
}

/// Puts words beside each other like a text, line by line, on one baseline. A button is as high as its line and at least
/// 44 points wide. If its word is shorter, it reaches into the words beside it, and the gap stays a normal space.
private struct SentenceLayout: Layout {
    /// What each word has behind it. At the end of a line it needs no room.
    let space: CGFloat
    let lineSpacing: CGFloat

    private struct Place {
        let index: Int
        let x: CGFloat
        let size: CGSize
        let ascent: CGFloat
    }

    private struct Line {
        var places: [Place] = []
        var width: CGFloat = 0
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
    }

    private func height(of line: Line) -> CGFloat { line.ascent + line.descent + lineSpacing }

    private func lines(of subviews: Subviews, in width: CGFloat) -> [Line] {
        var lines = [Line()]
        for (index, subview) in subviews.enumerated() {
            // Without a proposal, a word has the size of its text. A phrase that is wider than the whole line breaks inside.
            var proposal = ProposedViewSize.unspecified
            var size = subview.sizeThatFits(proposal)
            if size.width - space > width {
                proposal = ProposedViewSize(width: width, height: nil)
                size = CGSize(width: width, height: subview.sizeThatFits(proposal).height)
            }
            let ascent = subview.dimensions(in: proposal)[VerticalAlignment.firstTextBaseline]
            var x = lines[lines.count - 1].width
            if x > 0, x + size.width - space > width {
                lines.append(Line())
                x = 0
            }
            var line = lines.removeLast()
            line.places.append(Place(index: index, x: x, size: size, ascent: ascent))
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
            width: proposal.width ?? lines.map(\.width).max() ?? 0,
            height: lines.map(height).reduce(0, +))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var y = bounds.minY
        for line in lines(of: subviews, in: bounds.width) {
            for place in line.places {
                let subview = subviews[place.index]
                let baseline = y + lineSpacing / 2 + line.ascent
                var frame = CGRect(
                    x: bounds.minX + place.x, y: baseline - place.ascent, width: place.size.width,
                    height: place.size.height)
                if subview[IsButton.self] {
                    let missing = max(0, IsButton.leastWidth - frame.width)
                    frame = frame.insetBy(dx: -missing / 2, dy: -lineSpacing / 2)
                }
                subview.place(at: frame.origin, proposal: ProposedViewSize(frame.size))
            }
            y += height(of: line)
        }
    }
}
