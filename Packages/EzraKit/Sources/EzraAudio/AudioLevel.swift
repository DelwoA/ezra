import Foundation

public enum AudioLevel {
    /// Quieter than this shows as no level. Speech near the phone is mostly between -40 and -10 dB.
    private static let floor: Float = -50

    /// The loudness of some samples, from 0 (silent) to 1 (as loud as the format allows).
    public static func level(of samples: some Collection<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        let meanSquare = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        guard meanSquare > 0 else { return 0 }
        let decibels = 10 * log10(meanSquare)
        return min(max(1 - decibels / floor, 0), 1)
    }
}
