import Foundation
import Testing

@testable import EzraIPC

@Suite struct KeyboardOptionsTests {
    private let world = TwoProcesses()

    @Test func theyReachTheKeyboard() {
        world.options = .init(
            hapticsEnabled: false, hapticStrength: .crisp, showsKeyboardTest: true, splitsKeys: false,
            hasGraphiteKeys: true, hasSmartPunctuation: false)
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.hapticsEnabled)
        #expect(world.client.hapticStrength == .crisp)
        #expect(world.client.showsKeyboardTest)
        #expect(world.client.splitsKeys == false)
        #expect(world.client.hasGraphiteKeys == true)
        #expect(world.client.hasSmartPunctuation == false)
    }

    @Test func aChangeInTheAppReachesAKeyboardOnScreen() {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.hapticStrength == .standard)
        world.host?.publish(setup: .ready, options: .init(hapticStrength: .crisp), now: world.now)
        world.refresh()
        #expect(world.client.hapticStrength == .crisp)
        // The app is gone, but its last word still counts.
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.hapticStrength == .crisp)
    }

    /// They are optional additions to version 1.
    @Test func aStatusWithoutThemIsStillReadable() throws {
        world.launchHost()
        world.killHost()
        var status = try #require(try world.hostStore.readStatus())
        status.hapticStrength = nil
        status.showsKeyboardTest = nil
        status.splitsKeys = nil
        status.hasGraphiteKeys = nil
        status.hasSmartPunctuation = nil
        status.ownCopy = nil
        status.memory = nil
        try world.hostStore.writeStatus(status)
        world.showKeyboard()
        #expect(world.client.state != .needsSetup(nil), "the status was read")
        #expect(world.client.hapticStrength == .standard)
        #expect(!world.client.showsKeyboardTest)
        #expect(world.client.splitsKeys == true, "nobody has switched it off")
        #expect(world.client.hasGraphiteKeys == false, "nobody has switched it on")
        #expect(world.client.hasSmartPunctuation == true, "nobody has switched it off")
        #expect(world.client.ownCopy == 0)
        #expect(world.client.clipboard == nil, "the app has not said anything, which is not the same as off")
        #expect(world.client.memoryOptions == nil, "nothing may be learned until the app has spoken")
    }

    /// The keyboard reads them between `appear` and `refresh`, because `refresh` can type a text to learn from.
    @Test func whatMayBeLearnedIsKnownBeforeTheFirstTextGoesIn() {
        world.launchHost()
        world.showKeyboard()
        world.hideKeyboard()
        world.losesSignals = true
        let memory = MemoryOptions(generation: Stamp(after: nil, now: world.now))
        world.options.memory = memory
        #expect(world.publishOptions())
        world.client.appear(now: world.now)
        #expect(world.client.memoryOptions == memory)
    }

    // MARK: How the keys look

    /// Catches a switch that is off again after the app or the keyboard was closed, and one that needs the signal. A
    /// signal that comes twice changes nothing.
    @Test func theKeysStayTogetherUntilTheUserSplitsThemAgain() {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.splitsKeys == true)
        #expect(world.client.hasGraphiteKeys == false)
        world.losesSignals = true
        world.options.splitsKeys = false
        world.options.hasGraphiteKeys = true
        world.options.hasSmartPunctuation = false
        #expect(world.publishOptions())
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.splitsKeys == false, "the app's last word counts after a crash")
        #expect(world.client.hasSmartPunctuation == false)
        #expect(world.client.hasGraphiteKeys == true)
        world.startHost()
        world.refresh()
        world.refresh()
        #expect(world.client.splitsKeys == false, "a new process of the app has not asked the user again")
        #expect(world.client.hasGraphiteKeys == true)
        world.options.splitsKeys = true
        world.options.hasGraphiteKeys = false
        world.options.hasSmartPunctuation = true
        #expect(world.publishOptions())
        world.refresh()
        #expect(world.client.hasSmartPunctuation == true)
        #expect(world.client.splitsKeys == true)
        #expect(world.client.hasGraphiteKeys == false)
    }

    /// Catches keys that jump apart or change their look because a file is missing, damaged or from a later build. That is no choice, and
    /// the keyboard then stays as it is.
    @Test(arguments: ["missing", "damaged", "later"])
    func aStatusThatCannotBeReadIsNoChoice(file kind: String) throws {
        world.showKeyboard()
        #expect(world.client.splitsKeys == nil, "the app has never run")
        #expect(world.client.hasGraphiteKeys == nil)
        world.options.splitsKeys = false
        world.options.hasGraphiteKeys = true
        world.launchHost()
        world.refresh()
        #expect(world.client.splitsKeys == false)
        world.killHost()
        let file = world.directory.appending(path: "ipc/status.json")
        let status = try String(contentsOf: file, encoding: .utf8)
        #expect(status.contains(#""v":1"#))
        switch kind {
        case "missing": try FileManager.default.removeItem(at: file)
        case "damaged": try Data(status.dropLast().utf8).write(to: file)
        default: try Data(status.replacing(#""v":1"#, with: #""v":2"#).utf8).write(to: file)
        }
        world.refresh()
        #expect(world.client.hasSmartPunctuation == nil)
        #expect(world.client.splitsKeys == nil)
        #expect(world.client.hasGraphiteKeys == nil)
    }

    // MARK: The clipboard history

    @Test func theChoiceForTheClipboardReachesTheKeyboard() {
        world.launchHost()
        world.showKeyboard()
        #expect(world.client.clipboard == nil)
        #expect(world.changeClipboard(isOn: true))
        world.refresh()
        #expect(world.client.clipboard?.isOn == true)
        #expect(world.client.clipboard == world.options.clipboard)
        // Clear all: still on, and another generation.
        let first = world.client.clipboard
        #expect(world.changeClipboard(isOn: true))
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.clipboard?.isOn == true)
        #expect(world.client.clipboard != first, "the app's last word counts after a crash")
    }

    /// iOS answers as if nothing had been saved when the app starts before the first unlock. Catches a start that
    /// switches the history off, for the running app and for one that has just been launched.
    @Test func anAppThatCannotReadItsSettingsTakesNothingBack() {
        world.launchHost()
        world.changeClipboard(isOn: true)
        let chosen = world.options.clipboard
        world.options = KeyboardOptions()
        world.host?.publish(setup: .ready, options: world.options, now: world.now)
        world.refresh()
        #expect(world.client.clipboard == chosen)
        world.killHost()
        world.launchHost()
        world.refresh()
        #expect(world.client.clipboard == chosen)
        // A real choice still wins.
        world.options.clipboard = chosen
        world.changeClipboard(isOn: false)
        world.refresh()
        #expect(world.client.clipboard?.isOn == false)
    }

    /// `status.json` as the keyboard of TestFlight build 5 knows it.
    private struct EarlierStatus: Decodable {
        let v: Int
        let hostLaunchId: UUID
        let updatedAt: Date
        let requestId: UUID?
        let ackedSeq: Int?
        let phase: StatusRecord.Phase
        let recordingStartedAt: Date?
        let setup: StatusRecord.Setup
        let canRecord: Bool?
        let sessionExpiresAt: Date?
        let hapticsEnabled: Bool
        let hapticStrength: KeyboardOptions.HapticStrength?
        let appearance: String?
        let showsKeyboardTest: Bool?
        let error: StatusRecord.Failure?
    }

    /// iOS can keep the old keyboard running after an update. Catches a new field that ends its dictation.
    @Test func aKeyboardFromBeforeTheClipboardReadsTheStatus() throws {
        world.launchHost()
        world.changeClipboard(isOn: true)
        world.host?.publishOwnCopy(now: world.now)
        world.showKeyboard()
        world.startRecording()
        let data = try Data(contentsOf: world.directory.appending(path: "ipc/status.json"))
        for field in ["clipboard", "splitsKeys", "hasGraphiteKeys", "hasSmartPunctuation"] {
            #expect(String(decoding: data, as: UTF8.self).contains(field))
        }
        let status = try JSONDecoder().decode(EarlierStatus.self, from: data)
        #expect(status.v == 1, "another version would drop a dictation that still waits")
        #expect(IPCVersion.current == 1)
        #expect(status.phase == .recording)
        #expect(status.requestId == world.requestId)
    }

    /// The format of the choice. Catches a change that makes the keyboard lose the whole status after an update.
    @Test func theChoiceIsReadFromAFile() throws {
        world.launchHost()
        world.changeClipboard(isOn: true)
        let file = world.directory.appending(path: "ipc/status.json")
        var status = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        status["clipboard"] = [
            "isOn": false, "somethingLater": "list",
            "generation": ["milliseconds": 1_778_307_100_000, "id": "0F8FAD5B-D9CB-469F-A165-70867728950E"],
        ]
        try JSONSerialization.data(withJSONObject: status).write(to: file)
        world.refresh()
        let choice = try #require(world.client.clipboard)
        #expect(!choice.isOn)
        #expect(choice.generation.name == "1778307100000-0F8FAD5B-D9CB-469F-A165-70867728950E")
    }

    /// Catches a choice that stops at the app, and one that is lost when the user clears the history.
    @Test func theFormAndTheTimeReachTheKeyboard() throws {
        world.launchHost()
        world.changeClipboard(isOn: true)
        world.showKeyboard()
        #expect(world.client.clipboard?.layout == .cards)
        #expect(world.client.clipboard?.lifetime == .day)
        world.options.clipboard = world.options.clipboard?.with(layout: .list).with(lifetime: .hour)
        #expect(world.publishOptions())
        world.refresh()
        #expect(world.client.clipboard?.layout == .list)
        #expect(world.client.clipboard?.lifetime == .hour)
        world.changeClipboard(isOn: true)
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.clipboard?.layout == .list)
        #expect(world.client.clipboard?.lifetime == .hour)
    }

    /// Replaces the choice in the file, as another build would have written it.
    private func writeChoice(_ fields: [String: Any]) throws {
        let file = world.directory.appending(path: "ipc/status.json")
        var status = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        status["clipboard"] = fields.merging([
            "isOn": true,
            "generation": ["milliseconds": 1_778_307_100_000, "id": "0F8FAD5B-D9CB-469F-A165-70867728950E"],
        ]) { given, _ in given }
        try JSONSerialization.data(withJSONObject: status).write(to: file)
    }

    /// The names in the file, and a file from a build that had only `isOn` and `generation`. Catches a change that makes
    /// an update forget what the user has chosen.
    @Test func theFormAndTheTimeAreReadFromAFile() throws {
        world.launchHost()
        let id = "5D6C5A0E-7A33-4F0B-9C0B-2A4C1D3E5F60"
        try writeChoice([
            "layout": "list", "hoursKept": 168, "revision": 3, "cleared": ["milliseconds": 57, "id": id],
        ])
        world.refresh()
        #expect(world.client.clipboard?.cleared?.name == "57-\(id)")
        #expect(world.client.clipboard?.layout == .list)
        #expect(world.client.clipboard?.lifetime == .week)
        try writeChoice([:])
        world.refresh()
        #expect(world.client.clipboard?.isOn == true)
        #expect(world.client.clipboard?.layout == .cards)
        #expect(world.client.clipboard?.lifetime == .day)
    }

    /// Catches a value of a later build that costs this one the whole status, and the user his dictation.
    @Test func aValueThatOnlyALaterBuildKnowsIsNoDamage() throws {
        world.launchHost()
        world.showKeyboard()
        try writeChoice(["layout": "spiral", "hoursKept": 720, "revision": "many", "cleared": "all"])
        world.refresh()
        #expect(world.client.state == .ready)
        #expect(world.client.clipboard?.isOn == true)
        #expect(world.client.clipboard?.layout == .cards)
        #expect(world.client.clipboard?.lifetime == .day)
    }

    /// The choice as the first build with a clipboard history knows it. Catches a new field that takes the history away
    /// from a keyboard that still runs after an update.
    @Test func aKeyboardFromBeforeTheFormReadsTheChoice() throws {
        struct EarlierStatus: Decodable {
            struct Choice: Decodable {
                let isOn: Bool
                let generation: Stamp
            }
            let v: Int
            let clipboard: Choice?
        }
        world.launchHost()
        world.changeClipboard(isOn: true)
        world.options.clipboard = ClipboardOptions(
            isOn: true, after: world.options.clipboard, isClearAll: true, now: world.now
        ).with(layout: .list, lifetime: .week)
        #expect(world.publishOptions())
        world.host?.publishOwnCopy(now: world.now)
        let data = try Data(contentsOf: world.directory.appending(path: "ipc/status.json"))
        let status = try JSONDecoder().decode(EarlierStatus.self, from: data)
        #expect(status.v == IPCVersion.current)
        #expect(status.clipboard?.isOn == true)
        #expect(status.clipboard?.generation == world.options.clipboard?.generation)
    }

    /// Catches a number that the next change of the status takes away, one that does not survive the app, because the
    /// keyboard may look only much later, and one that comes twice.
    @Test func theAppsOwnCopyReachesTheKeyboard() {
        world.launchHost()
        #expect(world.client.ownCopy == nil, "nobody knows")
        world.showKeyboard()
        #expect(world.client.ownCopy == 0, "it has made none")
        world.host?.publishOwnCopy(now: world.now)
        world.refresh()
        let first = world.client.ownCopy
        #expect(first != 0)
        world.host?.publishOwnCopy(now: world.now)
        world.refresh()
        let second = world.client.ownCopy
        #expect(second != first, "also in the same moment")
        world.setSession(expiresAt: world.now + 900)
        #expect(world.publishOptions())
        world.killHost()
        world.launchHost()
        world.restartKeyboard()
        #expect(world.client.ownCopy == second)
    }

    // MARK: The keyboard test

    /// Catches a test that everyone sees, and one that stays after the switch is off again. The signal is lost
    /// here, so the keyboard finds out when it next comes on screen.
    @Test func theKeyboardTestIsThereOnlyWhileTheSwitchIsOn() {
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.showsKeyboardTest)
        #expect(!KeyboardShortcut.offered(canOpenApp: true, showsKeyboardTest: false).contains(.keyboardTest))
        world.host?.publish(setup: .ready, options: .init(showsKeyboardTest: true), now: world.now)
        world.killHost()
        world.restartKeyboard()
        #expect(world.client.showsKeyboardTest, "the app's last word counts after a crash")
        world.launchHost()
        world.showKeyboard()
        #expect(!world.client.showsKeyboardTest)
    }

    /// Catches a test that disappears together with the shortcuts into the app, or that brings them back while
    /// nothing may open the app.
    @Test func theKeyboardTestDoesNotDependOnTheHandoff() {
        #expect(KeyboardShortcut.offered(canOpenApp: false, showsKeyboardTest: false).isEmpty)
        #expect(KeyboardShortcut.offered(canOpenApp: false, showsKeyboardTest: true) == [.keyboardTest])
        #expect(
            KeyboardShortcut.offered(canOpenApp: true, showsKeyboardTest: true)
                == [.page(.customize), .page(.glossary), .keyboardTest])
    }

    /// The green dot promises that the app does not have to open.
    @Test func aSessionIsLiveOnlyWhileTheHostCanRecord() {
        world.launchHost()
        world.showKeyboard()
        #expect(
            !world.client.isSessionLive(now: world.now), "the app is on screen, but the microphone is off")
        world.setSession(expiresAt: world.now + 900)
        world.refresh()
        #expect(world.client.isSessionLive(now: world.now))
        #expect(!world.client.isSessionLive(now: world.now + 900))
        world.setSession(expiresAt: nil)
        world.refresh()
        #expect(!world.client.isSessionLive(now: world.now))
        world.setSession(expiresAt: world.now + 900)
        world.killHost()
        world.showKeyboard()
        #expect(!world.client.isSessionLive(now: world.now), "nobody answers")
    }
}
