import Foundation

/// What the app can know about its keyboard.
///
/// iOS has no answer to "does my keyboard have Full Access?". Only a keyboard with Full Access can write its
/// marker, so a marker proves it was on at that moment. Two later observations take the proof away again.
public struct KeyboardEvidence: Equatable, Sendable {
    public enum FullAccess: Equatable, Sendable {
        case on
        case off
        /// The keyboard has not opened since it was added.
        case unconfirmed
    }

    /// Whether the keyboard is among the active ones. Nil if iOS does not say.
    public var isListed: Bool?
    /// The date in the keyboard's marker.
    public var reportedAt: Date?
    /// When the keyboard was on screen in this app without writing its marker.
    public var silentAt: Date?
    /// When it was last found missing from the active keyboards.
    public var removedAt: Date?

    public init(
        isListed: Bool? = nil, reportedAt: Date? = nil, silentAt: Date? = nil, removedAt: Date? = nil
    ) {
        self.isListed = isListed
        self.reportedAt = reportedAt
        self.silentAt = silentAt
        self.removedAt = removedAt
    }

    public var isAdded: Bool { isListed ?? (reportedAt != nil) }

    public var fullAccess: FullAccess {
        guard isAdded else { return .unconfirmed }
        let removed = removedAt ?? .distantPast
        if let silentAt, silentAt > removed, silentAt > reportedAt ?? .distantPast { return .off }
        guard let reportedAt, reportedAt > removed else { return .unconfirmed }
        return .on
    }

    /// How long the keyboard may take from its appearance until its marker is there. Starting it is slow the
    /// first time.
    public static let patience: TimeInterval = 4

    /// The keyboard came on screen in this app at `date`, and its time is up. A marker from just before counts
    /// too, because the keyboard can be faster than the news that it is there.
    public mutating func checkReport(since date: Date, now: Date) {
        if (reportedAt ?? .distantPast) < date.addingTimeInterval(-2) { silentAt = now }
    }

    /// Call each time the list was read.
    public mutating func update(isListed: Bool?, now: Date) {
        self.isListed = isListed
        if isListed == false { removedAt = now }
    }

    /// The user goes to Settings to turn Full Access on, so what was seen before no longer counts.
    public mutating func forgetSilence() { silentAt = nil }
}
