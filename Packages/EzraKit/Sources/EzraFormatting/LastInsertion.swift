import Foundation

/// What the keyboard can see around the cursor. iOS may show only part of the text, or nothing.
public struct CursorContext: Equatable, Sendable {
    public var before: String
    public var after: String
    public var hasSelection: Bool
    /// The text field, as iOS identifies it. Nil when iOS does not say.
    public var field: UUID?

    public init(before: String?, after: String?, hasSelection: Bool = false, field: UUID?) {
        self.before = before ?? ""
        self.after = after ?? ""
        self.hasSelection = hasSelection
        self.field = field
    }
}

/// Remembers the last insertion so that it can be undone once.
///
/// The keyboard clears it on any key press, and passes on every change iOS reports. `deletionCount` is the
/// last line of defence: it refuses unless the text around the cursor is what the insertion left behind.
public struct LastInsertion: Equatable, Sendable {
    /// iOS may show only the end of a long text. A shorter match than this could be chance.
    static let minimumVisibleMatch = 8

    private struct Insertion: Equatable, Sendable {
        let text: String
        /// Everything that should be visible before the cursor now, and the rest of the surroundings.
        let expected: CursorContext
    }

    private var insertion: Insertion?
    /// iOS also reports our own insertion as a change, sometimes before the new text is visible.
    private var expectsOwnChange = false

    public init() {}

    /// - Parameter context: what was visible just before the insertion.
    public mutating func record(_ text: String, insertedAt context: CursorContext) {
        guard !text.isEmpty else { return clear() }
        var expected = context
        expected.before += text
        expected.hasSelection = false
        insertion = Insertion(text: text, expected: expected)
        expectsOwnChange = true
    }

    /// Call for every change of text or cursor that iOS reports.
    public mutating func contextChanged(to context: CursorContext) {
        // iOS says nothing about the field for a moment while text changes. The next report counts.
        guard context.field != nil else { return }
        if expectsOwnChange, context.field == insertion?.expected.field {
            expectsOwnChange = false
            return
        }
        if deletionCount(in: context) == nil { clear() }
    }

    public mutating func clear() {
        insertion = nil
        expectsOwnChange = false
    }

    public var isEmpty: Bool { insertion == nil }

    /// How many characters to delete before the cursor, or nil when undo is not safe.
    public func deletionCount(in context: CursorContext) -> Int? {
        guard let insertion, !context.hasSelection, let field = context.field,
            field == insertion.expected.field,
            context.after == insertion.expected.after
        else { return nil }
        let expected = insertion.expected.before
        guard context.before.hasSuffix(expected) || expected.hasSuffix(context.before) else { return nil }
        let isFullyVisible = context.before.hasSuffix(insertion.text)
        guard isFullyVisible || context.before.count >= Self.minimumVisibleMatch else { return nil }
        return insertion.text.count
    }
}
