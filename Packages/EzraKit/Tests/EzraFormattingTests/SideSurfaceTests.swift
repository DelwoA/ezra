import CoreGraphics
import EzraFormatting
import Foundation
import Testing

/// The colours are those of the dark and of the light keyboard.
@Suite struct SideSurfaceTests {
    private struct Pixels {
        let width: Int
        let height: Int
        private let bytes: [UInt8]

        init(isDark: Bool) throws {
            let image = try #require(
                isDark
                    ? SideSurface.picture(edge: Self.grey(0x1F), middle: Self.grey(0x11))
                    : SideSurface.picture(edge: Self.grey(0xE2), middle: Self.grey(0xCF)))
            width = image.width
            height = image.height
            bytes = Array(try #require(image.dataProvider?.data) as Data)
            #expect(bytes.count == width * height * 4)
        }

        private static func grey(_ level: Double) -> SideSurface.Color {
            (level / 255, level / 255, level / 255)
        }

        func alpha(_ x: Int, _ y: Int) -> Int { Int(bytes[(y * width + x) * 4 + 3]) }

        /// What the eye sees where this lies over iOS's grey.
        func level(_ x: Int, _ y: Int, over grey: Int) -> Double {
            Double(bytes[(y * width + x) * 4]) + Double(grey) * (1 - Double(alpha(x, y)) / 255)
        }

        /// The place in the picture for one on a keyboard of this size, of which only the middle is stretched.
        func place(of point: CGPoint, in size: CGSize) -> (x: Int, y: Int) {
            func pixel(_ value: CGFloat, of length: CGFloat, first: Int, last: Int) -> Int {
                if value < CGFloat(first) { return Int(value) }
                return value < length - CGFloat(last)
                    ? first : first + 1 + last - Int((length - value).rounded(.up))
            }
            return (
                pixel(point.x, of: size.width, first: SideSurface.side, last: SideSurface.side),
                pixel(point.y, of: size.height, first: SideSurface.top, last: SideSurface.bottom)
            )
        }
    }

    /// A step to iOS's own grey would show as an edge around the keyboard.
    @Test(arguments: [true, false]) func everyEdgeEndsAtNothing(isDark: Bool) throws {
        let pixels = try Pixels(isDark: isDark)
        for x in 0..<pixels.width {
            #expect(pixels.alpha(x, 0) == 0)
            #expect(pixels.alpha(x, pixels.height - 1) == 0)
        }
        for y in 0..<pixels.height {
            #expect(pixels.alpha(0, y) == 0)
            #expect(pixels.alpha(pixels.width - 1, y) == 0)
        }
    }

    /// Two neighbours differ by less than one of the 256 levels of a screen, and by one more through rounding.
    @Test(arguments: [true, false]) func nowhereIsThereAStep(isDark: Bool) throws {
        let pixels = try Pixels(isDark: isDark)
        let grey = isDark ? 0x1F : 0xE2
        var largest = 0.0
        for y in 1..<pixels.height {
            for x in 1..<pixels.width {
                let level = pixels.level(x, y, over: grey)
                largest = max(
                    largest, abs(level - pixels.level(x - 1, y, over: grey)),
                    abs(level - pixels.level(x, y - 1, over: grey)))
            }
        }
        #expect(largest < 2)
    }

    /// The app in front must not shine through between the keys, in the gap or behind the words above them.
    @Test(arguments: [692, 667, 618, 578] as [CGFloat]) func nothingShinesThroughBetweenTheKeys(
        width: CGFloat
    ) throws {
        let pixels = try Pixels(isDark: true)
        let size = CGSize(width: width, height: 206)
        var weakest = 255
        for x in stride(from: 14.5, to: width - 14, by: 1) {
            for y in stride(from: 14.5, to: size.height - 14, by: 1) {
                let place = pixels.place(of: CGPoint(x: x, y: y), in: size)
                weakest = min(weakest, pixels.alpha(place.x, place.y))
            }
        }
        #expect(weakest == 255)
    }

    /// Both halves, and the gap between them, lie on the same grey.
    @Test(arguments: [692, 667, 618, 578] as [CGFloat]) func theGreyIsEvenBehindBothHalves(width: CGFloat)
        throws
    {
        let pixels = try Pixels(isDark: true)
        let size = CGSize(width: width, height: 206)
        var levels: Set<Double> = []
        for x in stride(from: 118.5, to: width - 118, by: 1) {
            for y in stride(from: 44.5, to: size.height - 54, by: 1) {
                let place = pixels.place(of: CGPoint(x: x, y: y), in: size)
                levels.insert(pixels.level(place.x, place.y, over: 0x1F))
            }
        }
        #expect(levels == [0x11])
    }

    /// As drawn in the design. A shorter way to the full depth showed as an edge beside A and L.
    @Test(arguments: [(28, 0.2), (76, 0.75), (118, 1)]) func theDepthGrowsSlowlyFromBothSides(
        distance: Int, depth: Double
    ) throws {
        let pixels = try Pixels(isDark: false)
        for x in [distance, pixels.width - 1 - distance] {
            let level = pixels.level(x, SideSurface.top, over: 0xE2)
            #expect(abs(level - (0xE2 - (0xE2 - 0xCF) * depth)) <= 0.5)
        }
    }

    /// It stays in memory as long as the keyboard. One picture as large as the keyboard would need 5 MB.
    @Test func itIsSmall() throws {
        let pixels = try Pixels(isDark: true)
        #expect(pixels.width * pixels.height * 4 < 100_000)
    }
}
