import Testing

@testable import EzraSetup

@Suite struct SettingsGuideTests {
    private func words(_ goal: SettingsGuide.Goal, iOS version: Int) -> [String] {
        SettingsGuide.guide(to: goal, appName: "App", iOS: version).taps.map(\.words)
    }

    // Bug: an edit for one iOS version changes or loses the way through Settings on another.
    @Test(arguments: [18, 26, 27]) func theWayThroughSettings(iOS version: Int) {
        #expect(
            words(.keyboard, iOS: version) == [
                "Tap Keyboards", "Switch on App", "Switch on Allow Full Access", "Tap Allow",
                "Come back to App",
            ])
        #expect(
            words(.fullAccess, iOS: version) == [
                "Tap Keyboards", "Switch on Allow Full Access", "Tap Allow", "Come back to App",
            ])
        #expect(words(.microphone, iOS: version) == ["Switch on Microphone", "Come back to App"])
        #expect(
            words(.paste, iOS: version) == ["Tap Paste from Other Apps", "Tap Allow", "Come back to App"])
        #expect(
            SettingsGuide.guide(to: .fullAccess, appName: "App", iOS: version).inShort
                == "In Settings: Apps, App, Keyboards, then switch on Allow Full Access.")
    }

    // Bug: an iOS that did not exist when the app was built gets no instructions, or ends the app.
    @Test func aNewerIOSUsesTheLatestKnownWay() {
        #expect(words(.keyboard, iOS: 40) == words(.keyboard, iOS: 27))
    }
}
