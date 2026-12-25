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
    static let panel = Shade(dark: 0x141416, light: 0xE2E3E8)
    static let card = Shade(dark: 0x232326, light: 0xFFFFFF)
    static let raised = Shade(dark: 0x2B2B2F, light: 0xF0F0F2)
    static let hairline = Shade(dark: 0x2E2E33, light: 0xDCDCE2)
    /// Above a card, such as an alert.
    static let popup = Shade(dark: 0x3A3A40, light: 0xFFFFFF)
    /// The empty part of a progress ring, a dot still to come, and a switch that is off.
    static let track = Shade(dark: 0x3A3A40, light: 0xC9CAD1)

    // The keyboard. Its keys are lit from above, so each has a colour for the top and one for the bottom.
    /// What iOS 27 draws around a keyboard, as measured on an iPhone.
    static let strip = Shade(dark: 0x1F1F1F, light: 0xE2E3E8)
    /// The middle of the keyboard. Towards the edges it becomes iOS's grey.
    static let graphite = Shade(dark: 0x111113, light: 0xCFD0D7)
    static let keyTop = Shade(dark: 0x45454C, light: 0xFFFFFF)
    static let keyBottom = Shade(dark: 0x37373C, light: 0xF7F7F9)
    static let keyPressed = Shade(dark: 0x5C5C64, light: 0xC9CAD1)
    static let functionKeyTop = Shade(dark: 0x2C2C31, light: 0xB9BBC5)
    static let functionKeyBottom = Shade(dark: 0x252529, light: 0xB0B2BD)
    static let functionKeyPressed = Shade(dark: 0x45454C, light: 0xFFFFFF)
    // The same keyboard with flat keys, which is how Apple's looks. All of them as measured on an iPhone with iOS 27.3.
    static let flatKey = Shade(dark: 0x434343, light: 0xFFFFFF)
    static let flatKeyPressed = Shade(dark: 0x676767, light: 0xE5E5E5)
    static let flatFunctionKeyPressed = Shade(dark: 0x676767, light: 0xC5C5C9)
    /// Return where there is nothing to send yet.
    static let flatKeyDisabled = Shade(dark: 0x797979, light: 0xC0C1C5)
    /// While the space bar is a trackpad. The letters all but go, and in light they do.
    static let flatKeyResting = Shade(dark: 0x393939, light: 0xF2F2F7)
    static let flatTextResting = Shade(dark: 0x787878, light: 0xF2F2F7)
    static let flatText = Shade(dark: 0xFFFFFF, light: 0x000000)
    static let flatPopup = Shade(dark: 0x444444, light: 0xFFFFFF)
    /// The letter above a pressed key.
    static let popupTop = Shade(dark: 0x5A5A62, light: 0xFFFFFF)
    static let popupBottom = Shade(dark: 0x4A4A51, light: 0xFFFFFF)
    // These three are used mostly transparent: buttons on the grey, light on an edge, and the shadow below it.
    static let ink = Shade(dark: 0xFFFFFF, light: 0x141416)
    static let edgeLight = Shade(dark: 0xFFFFFF, light: 0xFFFFFF)
    static let shadow = Shade(dark: 0x000000, light: 0x141416)

    static let text = Shade(dark: 0xEDEDED, light: 0x141416)
    static let secondary = Shade(dark: 0xC8C8CC, light: 0x4A4A52)
    static let muted = Shade(dark: 0xA5A5A5, light: 0x6E6E78)
    /// The last words of a dictation, while more of them are still coming.
    static let liveSoft = Shade(dark: 0x888890, light: 0x666670)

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
