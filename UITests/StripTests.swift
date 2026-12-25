import XCTest

/// MEASURING ONLY, never merged. Each start of the keyboard tries the next way. See `tryACure`.
@MainActor
final class StripTests: KeyboardTestCase {
    func testTheStripAboveTheBar() {
        for round in 1...21 {
            let field = openSampleField("-appearance", "dark")
            let first = XCUIScreen.main.screenshot()
            sleep(2)
            let second = XCUIScreen.main.screenshot()
            type("z")
            sleep(1)
            let way = (field.value as? String ?? "").suffix(1)
            for (name, picture) in [("first", first), ("second", second)] {
                let attachment = XCTAttachment(screenshot: picture)
                attachment.name = "strip-way\(way)-round\(round)-\(name)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
}
