extension Key {
    /// Shift and delete react when the finger lands, and so do 123, #+= and ABC beside the other keys. The others wait, so
    /// that a slide can correct a miss.
    public var typesOnRelease: Bool { self != .shift && self != .delete }
}

/// What a finger that lands on a key sets off, and in which order.
public enum KeyLanding {
    /// The finger feels its key first. Changing the text asks another process, and what is felt after that is late.
    ///
    /// - Parameters:
    ///   - held: the keys under the other fingers, oldest first. In fast typing the next finger lands before the
    ///     last one lifts, and this types what the last one held.
    ///   - actsAtOnce: whether this key does something before the finger lifts.
    ///   - feel: gives the feedback for a key.
    ///   - type: does what a key does.
    ///   - endHeld: ends what the other fingers had begun, such as a slide from 123. After they have typed.
    public static func land(
        on key: Key, held: [Key], actsAtOnce: Bool, feel: (Key) -> Void, type: (Key) -> Void,
        endHeld: () -> Void = {}
    ) {
        feel(key)
        for key in held where key.typesOnRelease { type(key) }
        endHeld()
        if actsAtOnce { type(key) }
    }
}
