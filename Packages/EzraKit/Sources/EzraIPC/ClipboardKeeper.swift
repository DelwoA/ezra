import Foundation

/// Where the keyboard finds what was copied. In the keyboard that is iOS's clipboard.
public protocol PasteboardSource: Sendable {
    /// iOS asks the user nothing for these.
    ///
    /// Nil if its count and the number of items are those of `known`. It then asks iOS for nothing else, because the
    /// keyboard wants to know this every second.
    func facts(unlike known: PasteboardFacts?) async -> PasteboardFacts?
    /// Can make iOS ask the user, and then it returns only after the answer.
    func read() async -> PasteboardReading
    /// Puts a picture there, only for this iPhone and with `PasteboardFacts.ownMark`. Returns the count after that.
    func put(_ picture: ClipboardPicture) async -> Int
}

/// The history while the keyboard is there: when it looks at iOS's clipboard, what the panel shows, and when copies
/// are erased. `ClipboardClient` decides what may be read and kept.
///
/// It looks once a second while the keyboard is on the screen, because iOS tells a process only about the copies that
/// it makes itself. Only one look runs at a time, because a read can wait for the user as long as he likes. The panel
/// never waits for one: it shows what is kept, and an answer that comes after it has closed changes only the files.
@MainActor
public final class ClipboardKeeper {
    /// The line below the cards.
    public enum Note: Equatable, Sendable {
        /// Nothing special: how long copies are kept.
        case lifetime
        /// How many times a card was tapped since the panel opened.
        case added(Int)
        case lastCopy(ClipboardClient.Note)
        /// Something that the user wanted to erase is still there. A tap tries again.
        case notErased
        /// `ClipboardClient.maxPinned` copies are pinned. The user has to unpin one first.
        case tooManyPinned
        case notPinned
        case notUnpinned
        /// The picture that was tapped is on iOS's clipboard, and the user has to paste it.
        case pictureReady
        case pictureNotReady
    }

    /// Called when the panel has something else to show.
    public var onChange: (() -> Void)?
    /// Called when a copy has joined the history, also while the panel is closed. The user has to see that.
    public var onJoin: (() -> Void)?
    /// Whether something that must not be disturbed is in front, such as the listening sheet. The keyboard does not look
    /// at iOS's clipboard then, and catches up with the last copy afterwards.
    public var isCovered = false { didSet { if isCovered != oldValue { waitForNext() } } }
    /// Nil while the panel is closed, and until the files have been read.
    public private(set) var content: ClipboardClient.Content?
    /// Until the look that comes with opening the panel has ended. A copy that this look adds is no surprise.
    public private(set) var isOpening = false

    static let lookInterval: TimeInterval = 1
    /// iOS may wake the keyboard this much later, together with something else.
    private static let tolerance: TimeInterval = 0.2
    /// How long the panel may show an old time, and the longest that a copy can stay after the clock was changed.
    static let longestPause: TimeInterval = 60

    /// What the user wanted and did not get.
    private enum Failure {
        case erasing(ClipboardItem.ID)
        case erasingAll
        case tooManyPinned
        case pinning(ClipboardItem.ID, isPinned: Bool)
        case readying(ClipboardItem.ID)

        /// The others only explain.
        var isToDo: Bool {
            switch self {
            case .erasing, .erasingAll: true
            case .tooManyPinned, .pinning, .readying: false
            }
        }
    }

    private let client: ClipboardClient
    private let pasteboard: any PasteboardSource
    private let surroundings: () -> ClipboardSurroundings?
    private let now: () -> Date
    private let sleep: @Sendable (TimeInterval) async throws -> Void

    private var options: ClipboardOptions?
    private var isOnScreen = false
    private var isOpen = false
    /// What the client does runs one after the other, so that no look comes before the news from the app.
    private(set) var lastStep: Task<Void, Never>?

    /// The look that runs now.
    private(set) var running: ClipboardClient.Occasion?
    /// What the user wanted while a look was running, or a look that has to be done again.
    private var wish: ClipboardClient.Occasion?
    /// What the last look found.
    private var seen: PasteboardFacts?
    /// What the app had said about its own copies at that look.
    private var heardOwnCopy: Int?

    /// When the next copy has to go.
    private var due: Date?
    private var refreshedAt = Date.distantPast
    /// The wait for the next look, or for the next copy that is due.
    private(set) var pause: Task<Void, Never>?

    /// The cards that were tapped since the panel opened, in this order.
    private var added: [ClipboardItem.ID] = []
    /// The picture that is on iOS's clipboard since the user has tapped it, and iOS's count since then.
    private var ready: (id: ClipboardItem.ID, change: Int)?
    /// Whether that was the last tap on a card.
    private var isReadyNews = false
    private var clientNote: ClipboardClient.Note?
    /// Whether a card was tapped after the note came up.
    private var isNoteRead = false
    /// iOS's count at the last look. The same note about another copy is news.
    private var lastChange: Int?
    private var failure: Failure?

    /// - Parameter surroundings: what is around the keyboard now. Asked again for each copy, because the field can
    ///   change. Nil if the keyboard is gone.
    public convenience init(
        client: ClipboardClient, pasteboard: some PasteboardSource,
        surroundings: @escaping () -> ClipboardSurroundings?
    ) {
        self.init(
            client: client, pasteboard: pasteboard, surroundings: surroundings, now: { .now },
            sleep: { [tolerance = Self.tolerance] in
                try await Task.sleep(for: .seconds($0), tolerance: .seconds(tolerance))
            })
    }

    init(
        client: ClipboardClient, pasteboard: some PasteboardSource,
        surroundings: @escaping () -> ClipboardSurroundings?, now: @escaping () -> Date,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void
    ) {
        self.client = client
        self.pasteboard = pasteboard
        self.surroundings = surroundings
        self.now = now
        self.sleep = sleep
    }

    deinit { pause?.cancel() }

    // MARK: The keyboard

    /// Call with what the app last said, each time it has been read. Before `appear`, so that nothing is collected
    /// for a history that the app has switched off meanwhile.
    public func follow(_ options: ClipboardOptions?) {
        guard options != self.options else { return }
        self.options = options
        seen = nil
        if wish == .asked { wish = .opened }
        inTurn {
            await self.client.follow(options)
            await self.refresh()
        }
    }

    /// How the user wants to see the copies.
    public var layout: ClipboardOptions.Layout { options?.layout ?? .cards }
    /// How long a copy stays.
    public var lifetime: ClipboardOptions.Lifetime { options?.lifetime ?? .day }

    /// The keyboard is on the screen. Erases what is due, also while the history is off.
    public func appear() {
        isOnScreen = true
        inTurn { await self.refresh() }
        look(.appeared)
    }

    public func disappear() {
        isOnScreen = false
        close()
    }

    // MARK: The panel

    /// Shows what is kept, and then looks for something new.
    public func open() {
        guard !isOpen else { return }
        isOpen = true
        isOpening = options?.isOn == true
        inTurn { await self.refresh(isFirst: true) }
        look(.opened)
    }

    /// Nothing that was copied stays in memory.
    public func close() {
        isOpen = false
        isOpening = false
        wish = nil
        content = nil
        added = []
        ready = nil
        clientNote = nil
        failure = nil
        waitForNext()
    }

    /// Nil if the card has just gone.
    public func item(_ id: ClipboardItem.ID) -> ClipboardItem? {
        guard case .items(let items) = content else { return nil }
        return items.first { $0.id == id }
    }

    /// What the card of a picture shows. The keeper does not hold on to it. Nil if the picture is gone or cannot be read.
    public func smallPicture(of id: ClipboardItem.ID) async -> Data? { await client.smallPicture(of: id) }

    /// The user has tapped this card, and its text is in the field.
    public func add(_ id: ClipboardItem.ID) {
        added.append(id)
        isReadyNews = false
        noteTap()
    }

    /// The user has tapped a picture. iOS lets a keyboard type nothing but text, so the picture goes on iOS's clipboard,
    /// and the user pastes it. Returns false if that did not work. The note then says why.
    @discardableResult
    public func makeReady(_ id: ClipboardItem.ID) async -> Bool {
        let picture = await client.picture(id)
        guard isOpen else { return false }
        guard let picture else {
            // Something that is still to be erased says more.
            if failure?.isToDo != true { failure = .readying(id) }
            // The card may be gone.
            await inTurn { await self.refresh() }.value
            return false
        }
        let change = await pasteboard.put(picture)
        guard isOpen else { return true }
        ready = (id, change)
        isReadyNews = true
        noteTap()
        // What was there before is gone, and so must be an offer to add it.
        look(.watched)
        return true
    }

    /// Whether this picture is on iOS's clipboard, for the user to paste it.
    public func isReady(_ id: ClipboardItem.ID) -> Bool { ready?.id == id }

    /// The user has read what only explains.
    private func noteTap() {
        isNoteRead = true
        if failure?.isToDo == false { failure = nil }
        onChange?()
    }

    /// The place of a card in the order of the taps, from 1. The last tap counts. Nil if it was not tapped.
    public func order(of id: ClipboardItem.ID) -> Int? {
        added.lastIndex(of: id).map { $0 + 1 }
    }

    public var note: Note {
        switch failure {
        case .erasing, .erasingAll: return .notErased
        case .tooManyPinned: return .tooManyPinned
        // If the card has gone meanwhile, there is nothing to say about it.
        case .pinning(let id, let isPinned) where item(id) != nil:
            return isPinned ? .notPinned : .notUnpinned
        case .readying(let id) where item(id) != nil: return .pictureNotReady
        case .pinning, .readying, nil: break
        }
        // Without the second step, the tap has done nothing that the user can see in the text.
        if ready != nil, isReadyNews { return .pictureReady }
        // Something to do stays until it is done. Something that only explains gives way to the next tap on a card.
        if let clientNote, clientNote.offersToRead || !isNoteRead { return .lastCopy(clientNote) }
        return added.isEmpty ? .lifetime : .added(added.count)
    }

    /// The user has tapped the note.
    public func tapNote() async {
        switch note {
        case .notErased:
            switch failure {
            case .erasingAll: await eraseAll()
            case .erasing(let id): await erase(id)
            case .tooManyPinned, .pinning, .readying, nil: break
            }
        case .lastCopy(let note) where note.offersToRead: look(.asked)
        case .lastCopy, .lifetime, .added, .tooManyPinned, .notPinned, .notUnpinned, .pictureReady,
            .pictureNotReady:
            break
        }
    }

    /// Keeps a copy until the user unpins it, or lets it go: then it is the newest of the others, and its time starts
    /// again. Returns false if that did not work. The note then says why.
    @discardableResult
    public func pin(_ id: ClipboardItem.ID, _ isPinned: Bool = true) async -> Bool {
        await inTurn {
            let time = self.now()
            let result =
                isPinned ? await self.client.pin(id, now: time) : await self.client.unpin(id, now: time)
            let failure: Failure? =
                switch result {
                case .done: nil
                case .tooMany: .tooManyPinned
                case .failed: .pinning(id, isPinned: isPinned)
                }
            self.failure = self.isOpen ? failure : nil
            await self.refresh()
            return result == .done
        }.value
    }

    /// Returns false if the copy is still there. The note then says so.
    @discardableResult
    public func erase(_ id: ClipboardItem.ID) async -> Bool {
        await erase(or: .erasing(id)) { await $0.delete(id) }
    }

    /// Erases every copy that is not pinned. Returns false if one is left. The note then says so.
    @discardableResult
    public func eraseAll() async -> Bool {
        await erase(or: .erasingAll) { await $0.eraseAll() }
    }

    private func erase(
        or failure: Failure, _ run: @escaping @Sendable (ClipboardClient) async -> Bool
    ) async -> Bool {
        await inTurn {
            let isDone = await run(self.client)
            self.failure = isDone || !self.isOpen ? nil : failure
            // What is on iOS's clipboard may be offered again.
            self.seen = nil
            await self.refresh()
            return isDone
        }.value
    }

    // MARK: Looking at iOS's clipboard

    private func look(_ occasion: ClipboardClient.Occasion) {
        guard options?.isOn == true, isWanted(occasion) else { return }
        if let running {
            // iOS may be asking the user just now. What he wants waits, and the rest comes again by itself. The second
            // tap of a quick double tap must not bring the question back after he has said no.
            if occasion.isWish, !(occasion == .asked && running.isWish) { wish = occasion }
            return
        }
        running = occasion
        Task {
            while let occasion = running {
                await carryOut(occasion)
                running = wish
                wish = nil
            }
        }
    }

    /// The panel or the keyboard may have gone since the look began.
    private func isWanted(_ occasion: ClipboardClient.Occasion) -> Bool {
        occasion.isWish ? isOpen : isOnScreen && !isCovered
    }

    private func carryOut(_ occasion: ClipboardClient.Occasion) async {
        // iOS can take a keyboard away without telling it. What is left of it must not note a copy that the next keyboard
        // is to find.
        guard let before = surroundings() else { return disappear() }
        // The app's word about its own copy can come after that copy was read, and the client has to hear it then. It is
        // asked for before the facts: a word that comes in between is about a copy that they may not have.
        let ownCopy = before.ownCopy
        let followed = options
        let isKnown = occasion == .watched && ownCopy == heardOwnCopy
        // Most looks end here, because nothing was copied.
        guard let facts = await pasteboard.facts(unlike: isKnown ? seen : nil) else { return }
        // The news from the app counts, and the cards that are kept come first. A question from iOS then covers a
        // finished panel.
        await lastStep?.value
        // iOS may have paused the keyboard here, and Clear all in the app came meanwhile. The facts are older than that, so
        // it looks again. A tap was about the copy of before, and not about the one that may be there now.
        guard options == followed else {
            wish = wish ?? (occasion == .asked ? .opened : occasion)
            return
        }
        // Nothing is noted yet, so the next look finds the copy again.
        guard isWanted(occasion), let isFieldPrivate = surroundings()?.isFieldPrivate else { return }
        let surroundings = ClipboardSurroundings(ownCopy: ownCopy, isFieldPrivate: isFieldPrivate)
        (seen, heardOwnCopy) = (facts, ownCopy)
        // The user has copied something else, and Paste would bring that. An older count is from before the tap.
        if let ready, facts.change > ready.change, !facts.isOwnCard { self.ready = nil }
        if let permit = await client.begin(facts, on: occasion, around: surroundings, now: now()) {
            // iOS must not ask for a panel that has closed while that was saved. The copy then counts as unfinished,
            // and is offered next time.
            if permit.mayMakeIOSAsk, !isWanted(occasion) { return }
            let reading = await pasteboard.read()
            if await client.finish(reading, permit, now: now()) { onJoin?() }
        } else if await client.hasToTryAgain {
            seen = nil
        }
        let isAnotherCopy = facts.change != lastChange
        lastChange = facts.change
        await inTurn {
            if isAnotherCopy { self.isNoteRead = false }
            await self.refresh()
        }.value
        if occasion == .opened { isOpening = false }
    }

    // MARK: Following the files and the clock

    @discardableResult
    private func inTurn<Result: Sendable>(
        _ step: @escaping @MainActor () async -> Result
    ) -> Task<Result, Never> {
        let previous = lastStep
        let task = Task {
            await previous?.value
            return await step()
        }
        lastStep = Task { _ = await task.value }
        return task
    }

    /// Erases what is due, and shows what is left.
    ///
    /// - Parameter isFirst: the look that comes with opening the panel is still to come. It reads a new copy, so an
    ///   offer to do that would only flash.
    private func refresh(isFirst: Bool = false) async {
        let time = now()
        refreshedAt = time
        due = await client.sweep(now: time)
        if isOpen {
            let content = await client.content(now: time)
            let note = await client.note
            // It may have closed in the meantime, and then nothing may come back.
            if isOpen { show(content, isFirst && note == .newCopy ? nil : note) }
        }
        waitForNext()
    }

    private func show(_ content: ClipboardClient.Content, _ note: ClipboardClient.Note?) {
        self.content = content
        if note != clientNote { isNoteRead = false }
        clientNote = note
        onChange?()
    }

    /// Waits for the next look or the next copy that is due, whichever comes first.
    private func waitForNext() {
        pause?.cancel()
        pause = nil
        guard isOnScreen, let seconds = secondsToNext else { return }
        pause = Task { [weak self, sleep] in
            guard (try? await sleep(seconds)) != nil, !Task.isCancelled else { return }
            self?.goOn()
        }
    }

    private var secondsToNext: TimeInterval? {
        if options?.isOn == true, !isCovered { return Self.lookInterval }
        return due.map { min(max($0.timeIntervalSince(now()), 1), Self.longestPause) }
    }

    private func goOn() {
        look(.watched)
        let time = now()
        // A clock that was set back counts too. Without a copy that has a time, and without a card that shows one,
        // nothing gets old.
        let isOld = abs(time.timeIntervalSince(refreshedAt)) >= Self.longestPause
        if due.map({ $0 <= time }) == true || isOld && (due != nil || isOpen) {
            inTurn { await self.refresh() }
        } else {
            waitForNext()
        }
    }
}

extension ClipboardClient.Occasion {
    /// Something that the user has just done in the panel.
    fileprivate var isWish: Bool {
        switch self {
        case .opened, .asked: true
        case .appeared, .watched: false
        }
    }
}
