import Foundation

/// A recording on the iPhone whose text is not written yet.
public struct SavedSound: Equatable, Sendable {
    /// Sound and text together stay no longer than this after the last word.
    public static let lifetime = ResultRecord.longestLifetime

    public let requestId: UUID
    /// When the last of it was written.
    public let changedAt: Date
    /// In seconds.
    public let duration: TimeInterval
    /// Writing its text has started before, and has not ended. It may be what ended the app.
    public let wasTried: Bool

    public init(requestId: UUID, changedAt: Date, duration: TimeInterval, wasTried: Bool) {
        self.requestId = requestId
        self.changedAt = changedAt
        self.duration = duration
        self.wasTried = wasTried
    }

    /// A time in the future counts as now.
    func expiresAt(now: Date) -> Date { min(changedAt, now).addingTimeInterval(Self.lifetime) }
}

/// The saved recordings, in the app's own container. This package knows nothing about sound, so the app connects them.
/// Only `HostSession` deletes one.
public protocol SavedSounds {
    /// Throws if a part of the answer is missing.
    func all() throws -> [SavedSound]
    /// Deleting what is gone is not an error.
    func delete(_ requestId: UUID) throws
    func setDate(_ date: Date, of requestId: UUID) throws
}

/// What a file says. One that cannot be read now, as before the first unlock, is not one that is damaged.
enum Found<Record: Equatable & Sendable>: Equatable, Sendable {
    /// There is no such file, or nobody will ever be able to read it.
    case nothing
    case unreadable
    case record(Record)

    init(_ read: () throws -> Record?) {
        do {
            self = try read().map(Found.record) ?? .nothing
        } catch is DecodingError {
            self = .nothing
        } catch {
            self = .unreadable
        }
    }
}

/// What happens to a saved recording. The only place that decides it.
///
/// The recording belongs to the request that the intent names. Nobody waits for any other one.
enum SoundDecision: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// The user threw it away, or started another dictation.
        case unwanted
        /// A keyboard has inserted its text, or has started to.
        case delivered
        case old
        /// The app died before anything was said.
        case empty
    }

    /// Nothing now. The next call decides again.
    case leave
    /// The text exists, and a second one could be inserted twice. Write this record, which lasts as long as the
    /// recording would have, and then delete the recording.
    case keepText(ResultRecord)
    /// The recording goes first. A text without its recording is safe, but a recording without the text and the receipt
    /// would become the same text again.
    case delete(Reason, withResult: Bool)
    /// Its text can be written.
    ///
    /// - Parameter byItself: false if that may have ended the app before. The user then decides.
    case recover(byItself: Bool)

    /// - Parameters:
    ///   - isRunning: this process records it, or writes its text.
    ///   - isThrownAway: the user said so in the app, which cannot write the intent.
    static func decide(
        _ sound: SavedSound, isRunning: Bool, isThrownAway: Bool, intent: Found<IntentRecord>,
        result: Found<ResultRecord>, receipt: Found<ReceiptRecord>, now: Date
    ) -> SoundDecision {
        if isRunning || intent == .unreadable || result == .unreadable || receipt == .unreadable {
            return .leave
        }
        if isThrownAway { return .delete(.unwanted, withResult: true) }
        if case .record(let intent) = intent,
            intent.desired == .cancel || intent.requestId != sound.requestId
        {
            return .delete(.unwanted, withResult: true)
        }
        if case .record(let receipt) = receipt {
            // One that is still open says that the text may be in the field. The keyboard asks the user.
            return .delete(.delivered, withResult: receipt.deliveredAt != nil)
        }
        let end = sound.expiresAt(now: now)
        if case .record(let result) = result {
            // A text also expires by itself.
            guard now < end else { return .delete(.old, withResult: false) }
            return .keepText(
                ResultRecord(
                    requestId: result.requestId, text: result.text, completedAt: result.completedAt,
                    keepUntil: min(result.keepUntil ?? end, end)))
        }
        if now >= end { return .delete(.old, withResult: true) }
        if sound.duration <= 0 { return .delete(.empty, withResult: true) }
        // Without an intent, no keyboard waits for the text.
        guard case .record = intent else { return .leave }
        return .recover(byItself: !sound.wasTried)
    }
}
