import Foundation

/// What a card or a row shows of a copy. It has two or three lines, and a copy can have thousands.
public struct ClipboardCard: Equatable, Sendable {
    /// Rounded down.
    public enum Age: Equatable, Sendable {
        case justNow
        case minutes(Int)
        case hours(Int)
        case days(Int)
    }

    static let previewLength = 200
    /// Longer copies say how many words they have, because the card cannot show it.
    static let shortText = 18

    public let isPicture: Bool
    /// The beginning, without empty lines, and without the first part of a web address. Empty for a picture.
    public let preview: String
    public let isLink: Bool
    /// Nil for a short copy. Only counts words with spaces between them.
    public let words: Int?
    /// Nil for a pinned copy, which has no time.
    public let age: Age?

    public var isPinned: Bool { age == nil }

    public init(_ item: ClipboardItem, now: Date) {
        let text = item.text ?? ""
        isPicture = item.content == .picture
        isLink = item.isLink
        // Far fewer characters than there may be, and more than the card needs, also with an indent in each line.
        let start = text.drop(while: \.isWhitespace).prefix(5 * Self.previewLength)
        let lines = start.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var preview = lines.joined(separator: "\n")
        if isLink, let scheme = preview.range(of: "://") { preview.removeSubrange(..<scheme.upperBound) }
        self.preview = String(preview.prefix(Self.previewLength))
        words = Self.countWords(in: text)
        age = item.isPinned ? nil : Age(seconds: now.timeIntervalSince(item.addedAt))
    }

    /// By bytes, because this runs for each card on the screen, and a copy can have 30,000 of them.
    private static func countWords(in text: String) -> Int? {
        var count = 0
        var isInWord = false
        for byte in text.utf8 {
            // The space, and the tab and line breaks.
            let isSpace = byte == 32 || (9...13).contains(byte)
            if !isSpace, !isInWord { count += 1 }
            isInWord = !isSpace
        }
        return count > shortText ? count : nil
    }
}

extension ClipboardCard.Age {
    fileprivate init(seconds: TimeInterval) {
        // A clock that was set back can make it less than nothing.
        let minutes = Int(max(0, seconds) / 60)
        self =
            switch minutes {
            case 0: .justNow
            case ..<60: .minutes(minutes)
            case ..<(24 * 60): .hours(minutes / 60)
            default: .days(minutes / (24 * 60))
            }
    }
}
