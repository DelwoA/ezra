/// The colours of the app, the keyboard and the Live Activity.
///
/// All three compile this file, because the Live Activity links no package. Each turns the values into its own
/// colour type. The dark values come first in the design, and the light ones follow them.
nonisolated enum Palette {
    nonisolated struct Shade: Sendable {
        /// As 0xRRGGBB.
        let dark: UInt32
        let light: UInt32
    }

    /// The launch screen has the dark value too, in the app's asset catalog.
    static let page = Shade(dark: 0x0E0E10, light: 0xF2F2F5)
    /// The light value is iOS's own colour behind a keyboard, which shows as a strip above ours.
    static let panel = Shade(dark: 0x141416, light: 0xE2E3E8)
    static let tray = Shade(dark: 0x1C1C1F, light: 0xC9CAD1)
    static let card = Shade(dark: 0x232326, light: 0xFFFFFF)
    static let raised = Shade(dark: 0x2B2B2F, light: 0xF0F0F2)
    /// Above everything else, such as the letter over a pressed key.
    static let popup = Shade(dark: 0x3A3A40, light: 0xFFFFFF)
    static let hairline = Shade(dark: 0x2E2E33, light: 0xDCDCE2)

    static let text = Shade(dark: 0xEDEDED, light: 0x141416)
    static let secondary = Shade(dark: 0xC8C8CC, light: 0x4A4A52)
    static let muted = Shade(dark: 0xA5A5A5, light: 0x6E6E78)

    static let accent = Shade(dark: 0xFF8F6E, light: 0xC64A29)
    /// While a finger is on an accent colour.
    static let accentPressed = Shade(dark: 0xC64A29, light: 0xA93B1E)
    static let accentHighlight = Shade(dark: 0xFFA68A, light: 0xC64A29)
    /// A running recording, and loud speech in the waveform.
    static let accentGlow = Shade(dark: 0xFF7A4F, light: 0xD9532B)
    static let onAccent = Shade(dark: 0x1F0E08, light: 0xFFFFFF)

    static let success = Shade(dark: 0x34D399, light: 0x047857)
    static let warning = Shade(dark: 0xFBBF24, light: 0xB45309)
    static let destructive = Shade(dark: 0xF87171, light: 0xB91C1C)
    static let neutral = Shade(dark: 0x94A3B8, light: 0x475569)
    /// Any of these colours behind text and symbols of the same colour.
    static let softOpacity = 0.16
    static let softOpacityInLight = 0.12
}

nonisolated extension Palette.Shade {
    /// Red, green and blue from 0 to 1.
    static func components(of value: UInt32) -> (red: Double, green: Double, blue: Double) {
        (
            Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255
        )
    }
}
