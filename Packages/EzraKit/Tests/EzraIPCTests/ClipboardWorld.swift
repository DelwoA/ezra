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
    /// iOS's count.
    private(set) var change = 57
    /// Nil while iOS's clipboard is empty.
    private(set) var copy: Copy?
    /// Whether iOS, or the user, says no when Ezra reads.
    var isRefused = false
    var secondsToRead: TimeInterval = 0.01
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

    /// What the app does after each change of the history, and each time it comes to the screen.
    func eraseInTheApp(_ disk: TestDisk = TestDisk()) throws {
        guard let options = processes.options.clipboard else { return }
        try ClipboardEraser(directory: directory, disk: disk.disk).erase(retiredBy: options)
    }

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

    var reading: PasteboardReading {
        PasteboardReading(change: change, text: isRefused ? nil : copy?.text, seconds: secondsToRead)
    }

    /// Everything the keyboard does at one occasion. Returns whether it read iOS's clipboard.
    @discardableResult
    func look(_ occasion: ClipboardClient.Occasion, with other: ClipboardClient? = nil) async -> Bool {
        let keyboard = other ?? keyboard
        guard let permit = await keyboard.begin(facts, on: occasion, now: now) else { return false }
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
