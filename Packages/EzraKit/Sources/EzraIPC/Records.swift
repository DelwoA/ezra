import Foundation

// The files the host app and the keyboard exchange. Section 5 of ARCHITECTURE_AND_PLAN.md is the contract.
// Changing or removing a field means raising `IPCVersion.current`. Adding an optional field does not.

public enum IPCVersion {
    public static let current = 1
}

/// A record that is stored as one JSON file. Readers ignore versions they do not know.
public protocol IPCRecord: Codable, Equatable, Sendable {
    var v: Int { get }
}

public enum DictationMode: String, Codable, CaseIterable, Sendable {
    case prompt
    case dictation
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
    /// How to format the text. It may change while the request is recorded, and the newest one counts.
    public let mode: DictationMode
    public let createdAt: Date
    public let expiresAt: Date

    public init(
        requestId: UUID, seq: Int, desired: Desired, mode: DictationMode, createdAt: Date, expiresAt: Date
    ) {
        v = IPCVersion.current
        self.requestId = requestId
        self.seq = seq
        self.desired = desired
        self.mode = mode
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
    public var setup: Setup
    /// Whether the host could start the microphone when it wrote this: it is on screen or has a session. Nil
    /// means yes, because hosts without this field stayed silent when they could not.
    public var canRecord: Bool?
    /// When the session ends without another use. Nil without a session.
    public var sessionExpiresAt: Date?
    public var hapticsEnabled: Bool
    /// The mode the user chose in the app. Nil from a host without this field, and the keyboard then keeps its own.
    public var defaultMode: DictationMode?
    /// Nil from a host without this field means `standard`.
    public var hapticStrength: KeyboardOptions.HapticStrength?
    /// Nil from a host without this field, and the keyboard then keeps the colours it has.
    public var appearance: KeyboardOptions.Appearance?
    public var error: Failure?

    public init(
        hostLaunchId: UUID, updatedAt: Date, requestId: UUID? = nil, ackedSeq: Int? = nil,
        phase: Phase = .idle, recordingStartedAt: Date? = nil,
        setup: Setup, canRecord: Bool? = nil, sessionExpiresAt: Date? = nil, hapticsEnabled: Bool = true,
        defaultMode: DictationMode? = nil, hapticStrength: KeyboardOptions.HapticStrength? = nil,
        appearance: KeyboardOptions.Appearance? = nil, error: Failure? = nil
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
        self.defaultMode = defaultMode
        self.hapticStrength = hapticStrength
        self.appearance = appearance
        self.error = error
    }

    public func acknowledges(_ intent: IntentRecord) -> Bool {
        guard let ackedSeq else { return false }
        return requestId == intent.requestId && ackedSeq >= intent.seq
    }

    /// The status a newly launched host writes over the one it finds. Work that an earlier process left
    /// unfinished has failed, and that process's session is over.
    public func afterRelaunch(hostLaunchId newLaunchId: UUID, at now: Date) -> StatusRecord {
        guard hostLaunchId != newLaunchId else { return self }
        var next = self
        next.hostLaunchId = newLaunchId
        next.updatedAt = now
        // The microphone stopped with the old process. The new one says so when it can record.
        next.canRecord = false
        next.sessionExpiresAt = nil
        if phase.isInProgress {
            next.phase = .failed
            next.error = .hostRestarted
        }
        return next
    }
}

/// `results/<id>.json`, written by the host.
public struct ResultRecord: IPCRecord {
    /// How long a result may be offered or kept.
    public static let lifetime: TimeInterval = 10 * 60

    public let v: Int
    public let requestId: UUID
    public let text: String
    public let completedAt: Date

    public init(requestId: UUID, text: String, completedAt: Date) {
        v = IPCVersion.current
        self.requestId = requestId
        self.text = text
        self.completedAt = completedAt
    }

    /// Also true when the clock moved back by more than the lifetime, so a result cannot live forever.
    public func isExpired(at now: Date) -> Bool {
        abs(now.timeIntervalSince(completedAt)) >= Self.lifetime
    }
}

/// `receipts/<id>.json`, written by the keyboard before and after it inserts a result.
public struct ReceiptRecord: IPCRecord {
    public let v: Int
    public let requestId: UUID
    public let claimedAt: Date
    public var deliveredAt: Date?

    public init(requestId: UUID, claimedAt: Date, deliveredAt: Date? = nil) {
        v = IPCVersion.current
        self.requestId = requestId
        self.claimedAt = claimedAt
        self.deliveredAt = deliveredAt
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
