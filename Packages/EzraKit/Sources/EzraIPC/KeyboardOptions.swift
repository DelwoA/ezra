import Foundation

/// What the user chooses in the app and the keyboard follows.
public struct KeyboardOptions: Equatable, Sendable {
    public enum HapticStrength: String, Codable, CaseIterable, Sendable {
        case subtle
        case standard
        case crisp
    }

    public var hapticsEnabled: Bool
    public var hapticStrength: HapticStrength
    /// Whether the keyboard offers its hidden test.
    public var showsKeyboardTest: Bool
    /// Whether the keys stand in two halves while the phone is on its side.
    public var splitsKeys: Bool
    /// Whether the keys are lit from above on a deeper grey. Otherwise they are flat.
    public var hasGraphiteKeys: Bool
    /// Whether the keys type curly quotes, and a dash for two hyphens.
    public var hasSmartPunctuation: Bool
    /// Nil until the user chooses, and while the app cannot read that choice.
    public var clipboard: ClipboardOptions?
    /// Nil until the app has come to the screen once, and while it cannot read the choice.
    public var memory: MemoryOptions?
    /// Nil while there is no model that the keyboard can use.
    public var dictation: DictationOptions?

    public init(
        hapticsEnabled: Bool = true, hapticStrength: HapticStrength = .standard,
        showsKeyboardTest: Bool = false, splitsKeys: Bool = true, hasGraphiteKeys: Bool = false,
        hasSmartPunctuation: Bool = true, clipboard: ClipboardOptions? = nil, memory: MemoryOptions? = nil,
        dictation: DictationOptions? = nil
    ) {
        self.hapticsEnabled = hapticsEnabled
        self.hapticStrength = hapticStrength
        self.showsKeyboardTest = showsKeyboardTest
        self.splitsKeys = splitsKeys
        self.hasGraphiteKeys = hasGraphiteKeys
        self.hasSmartPunctuation = hasSmartPunctuation
        self.clipboard = clipboard
        self.memory = memory
        self.dictation = dictation
    }
}

/// How the keyboard writes a dictation itself.
public struct DictationOptions: Codable, Equatable, Sendable {
    /// The folder of the model, inside `ModelLocation`.
    public var model: String
    public var removesFillers: Bool
    /// Whether words show while the user speaks.
    public var showsWords: Bool

    public init(model: String, removesFillers: Bool, showsWords: Bool) {
        self.model = model
        self.removesFillers = removesFillers
        self.showsWords = showsWords
    }
}

/// What the app says about the clipboard history.
///
/// Where this is nil, the app has not said anything: the keyboard keeps nothing new, and nobody erases anything
/// before its time.
public struct ClipboardOptions: Codable, Equatable, Sendable {
    /// How the keyboard shows the copies.
    public enum Layout: String, Codable, CaseIterable, Sendable {
        case cards
        case list
    }

    /// How long a copy stays, in hours. A pinned one stays until the user unpins it.
    public enum Lifetime: Int, Codable, CaseIterable, Sendable {
        case hour = 1
        case day = 24
        case week = 168

        /// For whoever does not know what the user has chosen, so that nothing is erased too early.
        static let longest = Lifetime.week

        var seconds: TimeInterval { TimeInterval(rawValue) * 60 * 60 }
    }

    private enum CodingKeys: String, CodingKey {
        case isOn, generation, cleared, layout, revision
        case lifetime = "hoursKept"
    }

    public let isOn: Bool
    /// The history that counts. Everything from an older generation is to be erased.
    public let generation: Stamp
    /// The generation that began with the last Clear all, so that nothing that was on iOS's clipboard then joins a later
    /// one by itself. The switch keeps it, because perhaps no keyboard has seen it yet. Nil if the user has never cleared
    /// the history, and from an app that does not send it.
    let cleared: Stamp?
    public private(set) var layout = Layout.cards
    public private(set) var lifetime = Lifetime.day
    /// Goes up when the user changes something else in the same generation. So the app can tell which of two choices
    /// is the newer one.
    private var revision = 0

    /// Call each time the user switches the history on or off, and for Clear all. Each of them starts a new
    /// generation and so retires what was kept until then. Not public, because the app has to go through
    /// `ClipboardHost`, which also tells the keyboard and erases.
    init(isOn: Bool, after previous: ClipboardOptions?, isClearAll: Bool = false, now: Date) {
        self.isOn = isOn
        generation = Stamp(after: previous?.generation, now: now)
        cleared = isClearAll ? generation : previous?.cleared
        guard let previous else { return }
        layout = previous.layout
        lifetime = previous.lifetime
    }

    /// All but the first two can be missing, or hold what only a later build knows. That must not cost the keyboard the
    /// whole status, and with it the dictation.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try values.decode(Bool.self, forKey: .isOn)
        generation = try values.decode(Stamp.self, forKey: .generation)
        cleared = try? values.decode(Stamp.self, forKey: .cleared)
        layout = (try? values.decode(Layout.self, forKey: .layout)) ?? .cards
        lifetime = (try? values.decode(Lifetime.self, forKey: .lifetime)) ?? .day
        revision = (try? values.decode(Int.self, forKey: .revision)) ?? 0
    }

    /// The same history in another form, or with another time for its copies. Nothing is retired. Not public, for the
    /// same reason as above.
    func with(layout: Layout? = nil, lifetime: Lifetime? = nil) -> ClipboardOptions {
        var next = self
        next.layout = layout ?? self.layout
        next.lifetime = lifetime ?? self.lifetime
        next.revision += 1
        return next
    }

    func isOlder(than other: ClipboardOptions) -> Bool {
        (generation, revision) < (other.generation, other.revision)
    }
}

/// What the app says about learning from what the user writes. Only `MemoryHost` makes another one.
///
/// Where this is nil, the app has not said anything: the keyboard uses nothing, learns nothing and deletes nothing.
public struct MemoryOptions: Codable, Equatable, Sendable {
    /// Off: nothing is used and nothing is added, and what is there stays.
    public private(set) var isOn = true
    /// Whether the keys may add something. What was learned from them is used all the same.
    public private(set) var fromTyping = true
    /// The same for dictations.
    public private(set) var fromDictation = true
    /// The folder that counts. Only the app makes it. Everything in another one is erased.
    public private(set) var generation: Stamp
    /// Goes up with every switch and every file that the app writes, so that the keyboard knows when to read again.
    public private(set) var revision = 0

    init(generation: Stamp) { self.generation = generation }

    /// For the erase button. The switches stay as they are.
    init(after previous: MemoryOptions, isOn: Bool, now: Date) {
        self = previous
        self.isOn = isOn
        generation = Stamp(after: previous.generation, now: now)
        revision = 0
    }

    /// Something that is missing, or that only a later build knows, must not cost the keyboard the whole status. It then
    /// learns less, and not more.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        generation = try values.decode(Stamp.self, forKey: .generation)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? false
        fromTyping = (try? values.decode(Bool.self, forKey: .fromTyping)) ?? false
        fromDictation = (try? values.decode(Bool.self, forKey: .fromDictation)) ?? false
        revision = (try? values.decode(Int.self, forKey: .revision)) ?? 0
    }

    public var learnsFromTyping: Bool { isOn && fromTyping }
    public var learnsFromDictation: Bool { isOn && fromDictation }

    /// For demo mode: the keyboard uses and learns nothing, whatever the user has chosen. This is no newer than the choice,
    /// so the next visit without demo mode goes back to that.
    public var paused: MemoryOptions {
        var next = self
        next.isOn = false
        return next
    }

    func with(isOn: Bool? = nil, fromTyping: Bool? = nil, fromDictation: Bool? = nil) -> MemoryOptions {
        var next = withNewFile
        next.isOn = isOn ?? self.isOn
        next.fromTyping = fromTyping ?? self.fromTyping
        next.fromDictation = fromDictation ?? self.fromDictation
        return next
    }

    func with(generation: Stamp) -> MemoryOptions {
        var next = withNewFile
        next.generation = generation
        return next
    }

    /// One of the files that the app writes has changed.
    var withNewFile: MemoryOptions {
        var next = self
        next.revision += 1
        return next
    }

    func isOlder(than other: MemoryOptions) -> Bool {
        (generation, revision) < (other.generation, other.revision)
    }
}
