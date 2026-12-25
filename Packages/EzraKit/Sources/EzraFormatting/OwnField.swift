import Foundation

/// A text field of the keyboard itself, such as the one of a search. While there is one, the keys write into it and not
/// into the app.
///
/// It has no cursor: everything happens at the end of the text. Its text exists only here, and goes with it.
public struct OwnField: Equatable, Sendable {
    /// Longer than any search. A key that is held down must not fill the memory.
    static let limit = 60

    public private(set) var text = ""
    /// Never on by itself: no search needs a capital.
    public private(set) var shift = ShiftState()
    /// What was there when the finger landed on delete.
    private var beforeDelete = ""

    public init() {}

    /// The keys that write, and shift. The others do nothing here.
    ///
    /// - Parameter time: in seconds, from a clock that never goes back.
    public mutating func press(_ key: Key, at time: TimeInterval) {
        switch key {
        case .character(let character): insert(shift.type(character), at: time)
        case .space: insert(" ", at: time)
        case .delete:
            beforeDelete = text
            delete(1, at: time)
        // `liftShift` ends it.
        case .shift: shift.press(at: time)
        case .enter, .layer, .globe: break
        }
    }

    public mutating func liftShift(isTap: Bool) { shift.lift(isTap: isTap) }
    public mutating func lockShift() { shift.lock() }
    /// The letters come back from the numbers and symbols.
    public mutating func startShiftOver() { shift.startOver() }

    /// A held delete key.
    ///
    /// - Returns: false if nothing goes this time: whole words are slower, and at some point nothing is left.
    public mutating func repeatDelete(tick: Int, at time: TimeInterval) -> Bool {
        let count = DeleteRepeat.count(tick: tick, before: text)
        guard count > 0, !text.isEmpty else { return false }
        delete(count, at: time)
        return true
    }

    /// A swipe to the left on delete. The first character went when the finger landed.
    public mutating func deleteRestOfWord(at time: TimeInterval) {
        delete(DeleteRepeat.restOfWord(before: beforeDelete, hadSelection: false), at: time)
    }

    public mutating func empty() { text = "" }

    private mutating func insert(_ new: String, at time: TimeInterval) {
        guard text.count < Self.limit else { return }
        change(to: text + new, at: time)
    }

    private mutating func delete(_ count: Int, at time: TimeInterval) {
        change(to: String(text.dropLast(count)), at: time)
    }

    /// Everything that changes the text ends a single shift, as in the field of an app.
    private mutating func change(to new: String, at time: TimeInterval) {
        shift.textChanged(from: new, capitals: .none, at: time)
        text = new
    }
}
