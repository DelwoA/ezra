import Foundation

/// What the keys do in a text field of the keyboard itself, such as the one of a search. While there is one, the keys
/// write into it and not into the app.
///
/// Only the field knows its text and its cursor, because the user changes both without a key too. So every key is told
/// where the cursor is, and says what has to change.
public struct OwnField: Equatable, Sendable {
    /// What is selected goes in any case.
    public struct Edit: Equatable, Sendable {
        /// How many characters go before the cursor or the selection.
        public var deletions = 0
        /// What comes in their place.
        public var insertion = ""
    }

    /// Longer than any search. A key that is held down must not fill the memory.
    static let limit = 60

    /// Never on by itself: no search needs a capital.
    public private(set) var shift = ShiftState()
    /// Where the cursor was when the finger landed on delete.
    private var beforeDelete: CursorContext?

    public init() {}

    /// The keys that write, and shift. The others do nothing here.
    ///
    /// - Parameter time: in seconds, from a clock that never goes back.
    /// - Returns: nil if the text stays as it is.
    public mutating func press(_ key: Key, at cursor: CursorContext, time: TimeInterval) -> Edit? {
        switch key {
        case .character(let character): return insert(shift.type(character), at: cursor, time: time)
        case .space: return insert(" ", at: cursor, time: time)
        case .delete:
            beforeDelete = cursor
            return delete(1, at: cursor, time: time)
        // `liftShift` ends it.
        case .shift:
            shift.press(at: time)
            return nil
        case .enter, .layer, .globe: return nil
        }
    }

    public mutating func liftShift(isTap: Bool) { shift.lift(isTap: isTap) }
    public mutating func lockShift() { shift.lock() }
    /// The letters come back from the numbers and symbols.
    public mutating func startShiftOver() { shift.startOver() }

    /// A held delete key.
    ///
    /// - Returns: nil if nothing goes this time: whole words are slower, and at some point nothing is left before the
    ///   cursor.
    public mutating func repeatDelete(tick: Int, at cursor: CursorContext, time: TimeInterval) -> Edit? {
        delete(DeleteRepeat.count(tick: tick, before: cursor.before), at: cursor, time: time)
    }

    /// A swipe to the left on delete. The first character, or the selection, went when the finger landed.
    public mutating func deleteRestOfWord(at cursor: CursorContext, time: TimeInterval) -> Edit? {
        let count = DeleteRepeat.restOfWord(
            before: beforeDelete?.before, hadSelection: beforeDelete?.hasSelection ?? false)
        return delete(count, at: cursor, time: time)
    }

    /// Everything that changes the text ends a single shift, as in the field of an app. The keys do it by themselves, so
    /// this is for the rest, such as Paste.
    public mutating func textChanged(at time: TimeInterval) {
        shift.textChanged(from: nil, capitals: .none, at: time)
    }

    /// What goes in when this is typed or pasted: one line, and only as much as there is room for.
    public static func fitting(_ text: String, at cursor: CursorContext) -> String {
        let room = max(0, limit - cursor.before.count - cursor.after.count)
        // A copy can be megabytes long, and a keyboard has no memory for a second one. The rest is for empty lines.
        return String(InsertionSpacing.onOneLine(String(text.prefix(10 * limit))).prefix(room))
    }

    private mutating func insert(_ new: String, at cursor: CursorContext, time: TimeInterval) -> Edit? {
        let fitting = Self.fitting(new, at: cursor)
        guard !fitting.isEmpty else { return nil }
        textChanged(at: time)
        return Edit(insertion: fitting)
    }

    private mutating func delete(_ count: Int, at cursor: CursorContext, time: TimeInterval) -> Edit? {
        guard count > 0 else { return nil }
        textChanged(at: time)
        if cursor.hasSelection { return Edit() }
        let deletions = min(count, cursor.before.count)
        return deletions > 0 ? Edit(deletions: deletions) : nil
    }
}

extension CursorContext {
    /// How far a text field has to move the cursor so that it passes this many characters. Text fields count in UTF-16,
    /// where one emoji is several long, and the cursor must never stand inside it.
    ///
    /// - Parameter characters: negative is to the left. It ends where the text ends.
    public func distance(passing characters: Int) -> Int {
        characters < 0
            ? -before.suffix(-characters).utf16.count : after.prefix(characters).utf16.count
    }
}
