import XCTest

/// The surface of the keys, which the user chooses in the app.
@MainActor
final class KeyLookUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(true)
    }

    /// Red, green and blue at this point of the screen.
    private func color(at point: CGPoint) throws -> [Int] {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let pixel = try XCTUnwrap(
            image.cropping(to: CGRect(x: point.x * scale, y: point.y * scale, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(
            CGContext(
                data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        )
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return bytes.prefix(3).map(Int.init)
    }

    /// How much lighter the space bar is at its top than at its bottom.
    private func depthOfAKey() throws -> Int {
        let frame = key("space").frame
        let (top, bottom) = (
            try color(at: CGPoint(x: frame.minX + 20, y: frame.minY + 6)),
            try color(at: CGPoint(x: frame.minX + 20, y: frame.maxY - 6))
        )
        return zip(top, bottom).map(-).max() ?? 0
    }

    /// Catches a switch that the keyboard does not follow, in either direction, and keys that are not flat at first.
    func testTheSwitchChangesTheSurface() throws {
        openSampleField("-appearance", "dark")
        XCTAssertEqual(try depthOfAKey(), 0, accuracy: 1)
        screenshot("keys-flat")

        setSwitch("graphite-keys", isOn: true)
        screenshot("graphite-switch")
        openSampleField("-appearance", "dark")
        XCTAssertGreaterThan(try depthOfAKey(), 5)
        screenshot("keys-graphite")

        setSwitch("graphite-keys", isOn: false)
        openSampleField("-appearance", "dark")
        XCTAssertEqual(try depthOfAKey(), 0, accuracy: 1)
    }
}
