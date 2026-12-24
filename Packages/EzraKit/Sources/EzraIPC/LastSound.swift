import Foundation

/// When the app last got sound for the dictation that it records. This is its sign of life.
///
/// The app writes the loudness right after it has saved a piece of sound, about ten times a second and not on the main
/// actor. So the date of that file moves on however busy the app is, and stands still as soon as no sound comes.
struct LastSound: Equatable, Sendable {
    /// Most gaps end here, so nothing is said yet.
    static let quiet: TimeInterval = 0.7
    /// About 15 pieces of sound are missing by now.
    static let stopped: TimeInterval = 1.5
    /// A file can be a moment younger than the time that was read before it.
    static let tolerance: TimeInterval = 1

    let date: Date
    /// How much was recorded by then.
    let elapsed: TimeInterval

    /// Nil if the files prove nothing: there is no loudness, or it is from the future, because the clock was set back.
    init?(startedAt: Date?, loudness: MeterReading?, now: Date) {
        let latest = now.addingTimeInterval(Self.tolerance)
        guard let startedAt, let loudness, loudness.writtenAt <= latest else { return nil }
        // An older loudness is of another dictation.
        date = startedAt <= latest ? max(loudness.writtenAt, startedAt) : loudness.writtenAt
        elapsed = max(0, date.timeIntervalSince(startedAt))
    }

    /// The app ends the recording by itself about now.
    private var isAtLimit: Bool { elapsed >= DictationLimit.duration - 1 }

    func isQuiet(at now: Date) -> Bool { now.timeIntervalSince(date) >= Self.quiet }

    /// Never at the limit: that is a normal end.
    func hasStopped(at now: Date) -> Bool {
        !isAtLimit && now.timeIntervalSince(date) >= Self.stopped
    }
}
