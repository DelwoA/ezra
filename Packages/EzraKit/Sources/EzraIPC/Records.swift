import Foundation

// The files the host app and the keyboard exchange. Section 5 of ARCHITECTURE_AND_PLAN.md is the contract.
// Changing a field, or removing one that a reader still needs, means raising `IPCVersion.current`. Adding an
// optional field does not, and neither does removing one that nobody reads: decoding skips what it does not know.

public enum IPCVersion {
    public static let current = 1
}

/// A record that is stored as one JSON file. Readers ignore versions they do not know.
public protocol IPCRecord: Codable, Equatable, Sendable {
    var v: Int { get }
}

/// `intent.json`, written by the keyboard: what the user wants now.
public struct IntentRecord: IPCRecord {
    public enum Desired: String, Codable, Sendable {
        case record
        case finish
        case cancel
    }

    public let v: Int
    public let requestId: UUID
    public let seq: Int
    public let desired: Desired
    public let createdAt: Date
    public let expiresAt: Date

    public init(requestId: UUID, seq: Int, desired: Desired, createdAt: Date, expiresAt: Date) {
        v = IPCVersion.current
        self.requestId = requestId
        self.seq = seq
        self.desired = desired
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    /// Only starting can come too late. A host that wakes up late must never start recording, but it must
    /// still obey a finish or cancel.
    public func isActionable(at now: Date) -> Bool {
        desired != .record || now < expiresAt
    }
}

/// `status.json`, written by the host: what it is doing.
public struct StatusRecord: IPCRecord {
    public enum Phase: String, Codable, Sendable {
        case idle
        case preparing
        case recording
        case transcribing
        case ready
        case cancelled
        case failed

        /// True while the host still owes the keyboard an outcome.
        public var isInProgress: Bool {
            switch self {
            case .preparing, .recording, .transcribing: true
            case .idle, .ready, .cancelled, .failed: false
            }
        }
    }

    public enum Setup: String, Codable, Sendable {
        case ready
        case needsMicrophone
        case needsModel
    }

    public enum Failure: String, Codable, Sendable {
        case microphoneDenied
        case modelMissing
        case interrupted
        case noSpeech
        case outOfMemory
        case engineFailed
        case hostRestarted
        /// Only from the host in the keyboard. A call or another app has the microphone.
        case microphoneInUse
        /// The same. iOS gives a keyboard no microphone at all, as in Lockdown Mode.
        case microphoneBlocked
        /// The same. The microphone started, or seemed to, and gave no sound.
        case microphoneSilent

        /// Nothing could be recorded, so the user has said nothing that could be lost.
        public var isOfMicrophone: Bool {
            switch self {
            case .microphoneDenied, .microphoneInUse, .microphoneBlocked, .microphoneSilent: true
            case .modelMissing, .interrupted, .noSpeech, .outOfMemory, .engineFailed, .hostRestarted: false
            }
        }
    }

    public let v: Int
    /// A new value for each launch of the host process.
    public var hostLaunchId: UUID
    public var updatedAt: Date
    public var requestId: UUID?
    public var ackedSeq: Int?
    public var phase: Phase
    /// When the first audio arrived. Nil before that.
    public var recordingStartedAt: Date?
    /// The newest words of the dictation that is being recorded, only for the listening sheet and never to insert.
    /// Empty before the first one. Nil if there are none to come, and from a host without this field.
    public var words: String?
    /// Whether the recording, or the sound in it, ended before the user stopped it, as with a call. Only while its text is
    /// written, once it is there, and while its recording is saved. Nil means no, also from a host without this field.
    public var wasCutOff: Bool?
    /// Whether the recording of this request is in a file of the app, so that its text can still be written after the
    /// app has died. True for all of it, false for only the beginning, because the iPhone was full. Nil for nothing, also
    /// from a host without this field.
    public var savesSound: Bool?
    /// When the iPhone had no room for more of the recording. Only while `savesSound` is false. Nil means that nobody
    /// knows, also from a host without this field.
    public var savedUntil: Date?
    public var setup: Setup
    /// Whether the host could start the microphone when it wrote this: it is on screen or has a session. Nil
    /// means yes, because hosts without this field stayed silent when they could not.
    public var canRecord: Bool?
    /// When the session ends without another use. Nil without a session.
    public var sessionExpiresAt: Date?
    public var hapticsEnabled: Bool
    /// Nil from a host without this field means `standard`.
    public var hapticStrength: KeyboardOptions.HapticStrength?
    /// Nil from a host without this field means false.
    public var showsKeyboardTest: Bool?
    /// Nil from a host without this field means true.
    public var splitsKeys: Bool?
    /// Nil from a host without this field means false.
    public var hasGraphiteKeys: Bool?
    /// Nil from a host without this field means true.
    public var hasSmartPunctuation: Bool?
    public var error: Failure?
    /// Nil from a host without this field, and from one that could not read the user's choice yet.
    public var clipboard: ClipboardOptions?
    /// Another number after each copy that the app itself has made. Nil if it has made none. iOS lets the keyboard read
    /// such a copy without asking, whatever the user has chosen in Settings.
    ///
    /// It is not iOS's count, because on an iPhone that is another one in the app than in the keyboard.
    public var ownCopy: Int?
    /// Nil from a host without this field, and from one that could not read the user's choice yet. The keyboard then uses
    /// nothing that was learned, and learns nothing.
    public var memory: MemoryOptions?
    /// What the keyboard needs to write a dictation itself. Nil from a host without this field, and as long as no model
    /// is there that the keyboard can use.
    public var dictation: DictationOptions?

    public init(
        hostLaunchId: UUID, updatedAt: Date, requestId: UUID? = nil, ackedSeq: Int? = nil,
        phase: Phase = .idle, recordingStartedAt: Date? = nil,
        setup: Setup, canRecord: Bool? = nil, sessionExpiresAt: Date? = nil, hapticsEnabled: Bool = true,
        hapticStrength: KeyboardOptions.HapticStrength? = nil,
        showsKeyboardTest: Bool? = nil, error: Failure? = nil
    ) {
        v = IPCVersion.current
        self.hostLaunchId = hostLaunchId
        self.updatedAt = updatedAt
        self.requestId = requestId
        self.ackedSeq = ackedSeq
        self.phase = phase
        self.recordingStartedAt = recordingStartedAt
        self.setup = setup
        self.canRecord = canRecord
        self.sessionExpiresAt = sessionExpiresAt
        self.hapticsEnabled = hapticsEnabled
        self.hapticStrength = hapticStrength
        self.showsKeyboardTest = showsKeyboardTest
        self.error = error
    }

    public func acknowledges(_ intent: IntentRecord) -> Bool {
        guard let ackedSeq else { return false }
        return requestId == intent.requestId && ackedSeq >= intent.seq
    }

    /// The status a newly launched host writes over the one it finds. Work that an earlier process left
    /// unfinished has failed, and that process's session is over.
    ///
    /// - Parameter hasSound: whether the recording of this request is there. The file knows better than the status, which
    ///   a full iPhone may not have taken.
    public func afterRelaunch(hostLaunchId newLaunchId: UUID, hasSound: Bool, at now: Date) -> StatusRecord {
        guard hostLaunchId != newLaunchId else { return self }
        var next = self
        next.hostLaunchId = newLaunchId
        next.updatedAt = now
        // The microphone stopped with the old process. The new one says so when it can record.
        next.canRecord = false
        next.sessionExpiresAt = nil
        next.savesSound = hasSound ? savesSound ?? true : nil
        if phase.isInProgress {
            next.phase = .failed
            next.error = .hostRestarted
            // The user was still speaking.
            if phase != .transcribing { next.wasCutOff = hasSound ? true : nil }
        }
        return next
    }
}

/// `results/<id>.json`, written by the host.
public struct ResultRecord: IPCRecord {
    /// How long a result may be offered or kept.
    public static let lifetime: TimeInterval = 10 * 60
    /// The same for a text with `keepUntil`. The keyboard can be off the screen for a whole call.
    public static let longestLifetime: TimeInterval = 24 * 60 * 60

    public let v: Int
    public let requestId: UUID
    public let text: String
    public let completedAt: Date
    /// Set for a recording that was cut off, and for a text that came late or from the saved recording. Nil means
    /// `lifetime` after `completedAt`, also from a host without this field.
    public let keepUntil: Date?

    public init(requestId: UUID, text: String, completedAt: Date, keepUntil: Date? = nil) {
        v = IPCVersion.current
        self.requestId = requestId
        self.text = text
        self.completedAt = completedAt
        self.keepUntil = keepUntil
    }

    /// Never less than `lifetime`, because iOS can pause the app after a cut and `keepUntil` can be over before there is
    /// a text. Never more than a day, whatever the file says.
    private var ownLifetime: TimeInterval {
        guard let keepUntil else { return Self.lifetime }
        return min(max(Self.lifetime, keepUntil.timeIntervalSince(completedAt)), Self.longestLifetime)
    }

    public var expiresAt: Date { completedAt.addingTimeInterval(ownLifetime) }

    /// Also true when the clock moved back by more than the lifetime, so a result cannot live forever.
    public func isExpired(at now: Date) -> Bool {
        abs(now.timeIntervalSince(completedAt)) >= ownLifetime
    }
}

/// `receipts/<id>.json`, written by the keyboard before and after it inserts a result.
public struct ReceiptRecord: IPCRecord {
    public let v: Int
    public let requestId: UUID
    public let claimedAt: Date
    public var deliveredAt: Date?
    /// Whether the app may learn from this text: the field wanted suggested words and was not private. Nil means no, also
    /// from a keyboard without this field, and while nothing is delivered.
    public var mayLearn: Bool?

    public init(requestId: UUID, claimedAt: Date, deliveredAt: Date? = nil, mayLearn: Bool? = nil) {
        v = IPCVersion.current
        self.requestId = requestId
        self.claimedAt = claimedAt
        self.deliveredAt = deliveredAt
        self.mayLearn = mayLearn
    }
}

/// `keyboard-seen.json`, written by the keyboard. The app cannot read the Full Access setting, but only a
/// keyboard with Full Access can write this file.
public struct KeyboardSeenRecord: IPCRecord {
    public let v: Int
    public let lastSeenAt: Date

    public init(lastSeenAt: Date) {
        v = IPCVersion.current
        self.lastSeenAt = lastSeenAt
    }
}
