/// Remembers the last insertion so that it can be undone once.
///
/// The keyboard clears it on any key press, edit or cursor move. `deletionCount` is the second line of
/// defence: it refuses when the text before the cursor is not the text that was inserted.
public struct LastInsertion: Equatable, Sendable {
    /// The proxy may show only the end of a long text. A shorter match than this could be chance.
    static let minimumVisibleMatch = 8

    public private(set) var text: String?

    public init() {}

    public mutating func record(_ inserted: String) {
        text = inserted.isEmpty ? nil : inserted
    }

    public mutating func clear() {
        text = nil
    }

    /// How many characters to delete before the cursor, or nil when undo is not safe.
    public func deletionCount(contextBeforeCursor: String?) -> Int? {
        guard let text, let context = contextBeforeCursor else { return nil }
        if context.hasSuffix(text) { return text.count }
        guard context.count >= Self.minimumVisibleMatch, text.hasSuffix(context) else { return nil }
        return text.count
    }
}
