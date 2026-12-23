/// How long the microphone stays ready after a dictation. The raw value is in minutes, and the app stores it.
public enum SessionTimeout: Int, CaseIterable, Identifiable, Sendable {
    case off = 0
    case oneMinute = 1
    case threeMinutes = 3
    case fiveMinutes = 5
    case fifteenMinutes = 15
    case oneHour = 60

    /// For everyone who has not chosen. Short, because the orange dot worries people who think they are done.
    public static let standard = SessionTimeout.oneMinute

    /// - Parameter storedMinutes: nil if the user never chose. A number that is no longer offered counts the same.
    public init(storedMinutes: Int?) {
        self = storedMinutes.flatMap(SessionTimeout.init(rawValue:)) ?? .standard
    }

    public var id: Int { rawValue }
    public var duration: Duration { .seconds(rawValue * 60) }
}
