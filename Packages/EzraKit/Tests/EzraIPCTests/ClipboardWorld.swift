import Foundation

@testable import EzraIPC

/// iOS's clipboard, the app, and keyboards that keep a history. The test moves all of them by hand.
final class ClipboardWorld {
    /// What the user copied last.
    struct Copy {
        var text: String?
        var types = ["public.utf8-plain-text"]
    }

    static let secretType = "org.nspasteboard.ConcealedType"

    let processes = TwoProcesses()
    /// What iOS's count says in a keyboard.
    private(set) var change = 57
    /// What it says in the app, at the same moment. On an iPhone, iOS counts for the app and the keyboard on their own.
    var changeInApp: Int { change + 6 }
    /// Nil while iOS's clipboard is empty.
    private(set) var copy: Copy?
    /// Whether iOS, or the user, says no when Ezra reads.
    var isRefused = false
    var secondsToRead: TimeInterval = 0.01
    /// Whether the field in front says that it is for a password, a code or a card.
    var isFieldPrivate = false
    /// How often Ezra has read iOS's clipboard.
    private(set) var reads = 0

    private(set) var disk = TestDisk()
    private(set) var keyboard: ClipboardClient

    var now: Date {
        get { processes.now }
        set { processes.now = newValue }
    }
    var directory: URL { processes.clipboardDirectory }
    var privateDirectory: URL { processes.directory.appending(path: "private") }
    var stateFile: URL { privateDirectory.appending(path: "clipboard/state.json") }
    var eraser: ClipboardEraser { ClipboardEraser(directory: directory) }
    var store: ClipboardStore { ClipboardStore(directory: directory, disk: ClipboardDisk()) }

    init() {
        keyboard = Self.makeKeyboard(processes, disk)
        processes.launchHost()
    }

    /// A world in which the user has switched the history on, and the keyboard knows.
    static func on() async -> ClipboardWorld {
        let world = ClipboardWorld()
        world.processes.changeClipboard(isOn: true)
        await world.followApp()
        return world
    }

    private static func makeKeyboard(_ processes: TwoProcesses, _ disk: TestDisk) -> ClipboardClient {
        ClipboardClient(
            directory: processes.clipboardDirectory,
            privateDirectory: processes.directory.appending(path: "private"), disk: disk.disk)
    }

    // MARK: Processes

    /// Another keyboard process, which exists beside the first one.
    func makeKeyboard(_ disk: TestDisk = TestDisk()) -> ClipboardClient {
        Self.makeKeyboard(processes, disk)
    }

    /// What the app has published.
    var published: ClipboardOptions? { (try? processes.keyboardStore.readStatus())??.clipboard }

    // MARK: The app

    /// Where iOS can end the app, besides the changes that it makes to the folder of the history.
    enum AppCrash: CaseIterable { case beforeSaving, beforePublishing, afterPublishing }

    /// The user taps Clear all in the app. Returns whether nothing is left to do.
    @discardableResult
    func clearInApp(_ disk: TestDisk = TestDisk(), dying crash: AppCrash? = nil) throws -> Bool {
        try change(isOn: true, isClearAll: true, disk, dying: crash)
    }

    /// The user switches the history on or off in the app. Returns whether nothing is left to do.
    @discardableResult
    func change(
        isOn: Bool, isClearAll: Bool = false, _ disk: TestDisk = TestDisk(), dying crash: AppCrash? = nil
    ) throws -> Bool {
        try ClipboardHost(directory: directory, disk: disk.disk).change(
            isOn: isOn, after: processes.options.clipboard, isClearAll: isClearAll, now: now,
            save: { try save($0, crash) }, publish: { try publish(crash) })
    }

    /// The app comes to the screen. Returns whether nothing is left to do.
    @discardableResult
    func visitApp(_ disk: TestDisk = TestDisk(), dying crash: AppCrash? = nil) throws -> Bool {
        try ClipboardHost(directory: directory, disk: disk.disk).visit(
            saved: processes.options.clipboard, published: processes.host?.status.clipboard, now: now,
            save: { try save($0, crash) }, publish: { try publish(crash) })
    }

    /// The app has ended, and the user opens it again.
    @discardableResult
    func reopenApp() throws -> Bool {
        processes.startHost()
        return try visitApp()
    }

    private func save(_ choice: ClipboardOptions, _ crash: AppCrash?) throws {
        if crash == .beforeSaving { throw TestDisk.Crash() }
        processes.options.clipboard = choice
    }

    private func publish(_ crash: AppCrash?) throws -> Bool {
        if crash == .beforePublishing { throw TestDisk.Crash() }
        let isPublished = processes.publishOptions()
        if crash == .afterPublishing { throw TestDisk.Crash() }
        return isPublished
    }

    /// Nobody can write `status.json` meanwhile, as on a full iPhone.
    func withoutStatus<Result>(_ run: () throws -> Result) throws -> Result {
        let folder = processes.directory.appending(path: "ipc").path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        return try run()
    }

    /// The user chooses another form or another time. Returns whether nothing is left to do.
    @discardableResult
    func choose(
        layout: ClipboardOptions.Layout? = nil, lifetime: ClipboardOptions.Lifetime? = nil,
        _ disk: TestDisk = TestDisk(), dying crash: AppCrash? = nil
    ) throws -> Bool {
        guard let saved = processes.options.clipboard else { return true }
        return try ClipboardHost(directory: directory, disk: disk.disk).change(
            saved, layout: layout, lifetime: lifetime, now: now, save: { try save($0, crash) },
            publish: { try publish(crash) })
    }

    /// The user copies something in the app, for example in its test field. iOS tells the app.
    func copyInApp(_ text: String?) {
        copy(text)
        processes.host?.publish(ownCopy: changeInApp, now: now)
    }

    // MARK: Keyboards

    func followApp() async {
        await keyboard.follow(published)
    }

    /// A new keyboard process, as after a crash. It comes on the screen, reads the status and looks.
    func restartKeyboard() async {
        disk = TestDisk()
        keyboard = Self.makeKeyboard(processes, disk)
        await followApp()
        await look(.appeared)
    }

    /// The count starts again, and the copy stays.
    func restartPhone() async {
        change = 0
        await restartKeyboard()
    }

    // MARK: iOS's clipboard

    func copy(_ text: String?, types: [String] = ["public.utf8-plain-text"]) {
        // Nobody copies twice in the same moment, and the order of the cards comes from the time.
        now += 1
        change += 1
        copy = Copy(text: text, types: types)
    }

    func emptyClipboard() {
        change += 1
        copy = nil
    }

    var facts: PasteboardFacts {
        PasteboardFacts(
            change: change, itemCount: copy == nil ? 0 : 1, types: copy?.types ?? [],
            hasText: copy?.text != nil, hasLink: false)
    }

    /// As the keyboard gets them from a status that it has just read.
    var surroundings: ClipboardSurroundings {
        ClipboardSurroundings(
            ownCopy: ((try? processes.keyboardStore.readStatus()) ?? nil).map { $0.ownCopy ?? 0 },
            isFieldPrivate: isFieldPrivate)
    }

    var reading: PasteboardReading {
        PasteboardReading(change: change, text: isRefused ? nil : copy?.text, seconds: secondsToRead)
    }

    /// Everything the keyboard does at one occasion. Returns whether it read iOS's clipboard.
    @discardableResult
    func look(_ occasion: ClipboardClient.Occasion, with other: ClipboardClient? = nil) async -> Bool {
        let keyboard = other ?? keyboard
        guard let permit = await keyboard.begin(facts, on: occasion, around: surroundings, now: now)
        else { return false }
        reads += 1
        await keyboard.finish(reading, permit, now: now)
        return true
    }

    // MARK: What is there

    /// The cards, or nil while there is no history to show.
    func items() async -> [ClipboardItem]? {
        guard case .items(let items) = await keyboard.content(now: now) else { return nil }
        return items
    }

    func cards() async -> [String]? {
        await items()?.map(\.text)
    }

    /// Every file below the clipboard's folder, hidden ones too, as a path from there.
    var files: [String] {
        let paths = (try? FileManager.default.subpathsOfDirectory(atPath: directory.path)) ?? []
        return paths.filter { path in
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(
                atPath: directory.appending(path: path).path, isDirectory: &isFolder)
            return !isFolder.boolValue
        }.sorted()
    }

    /// What those files hold.
    var textsOnDisk: [String] {
        files.compactMap { try? String(contentsOf: directory.appending(path: $0), encoding: .utf8) }
    }
}

// The user has left the time at 24 hours, as in most tests.

extension ClipboardEraser {
    @discardableResult
    func sweep(now: Date) -> Date? { sweep(lifetime: .day, now: now).next }
}

extension ClipboardStore {
    func load(_ generation: ClipboardStamp, now: Date) throws -> [ClipboardItem] {
        try load(generation, lifetime: .day, now: now)
    }

    @discardableResult
    func save(_ text: String, as name: ClipboardName, in generation: ClipboardStamp, now: Date) throws -> Bool
    {
        try save(text, as: name, in: generation, lifetime: .day, now: now)
    }
}
