import Foundation

/// What the hidden keyboard test found: whether the keyboard can record by itself, and how much memory it has.
///
/// The text is English on every phone, because the person who runs the test sends it to the people who build the
/// app. It holds numbers and error codes, and nothing that was said or typed.
public struct KeyboardTestReport: Equatable, Sendable {
    public enum Permission: String, Sendable {
        case granted = "allowed"
        case notAsked = "not asked yet"
        case denied = "not allowed"
    }

    /// One step of the recording. Each needs the one before it.
    public enum Step: Equatable, Sendable {
        case notReached
        case done
        case failed(String)

        /// The domain and the code are what Apple documents. The description can hold more than we want to show.
        public static func failed(_ error: any Error) -> Step {
            let error = error as NSError
            return .failed("\(error.domain) \(error.code)")
        }

        fileprivate var text: String {
            switch self {
            case .notReached: "not tried"
            case .done: "yes"
            case .failed(let reason): "no (\(reason))"
            }
        }
    }

    /// What happened between asking for the microphone and letting it go.
    public struct Recording: Equatable, Sendable {
        /// Quieter than this is silence: 80 dB below full scale. A real microphone is louder in any room, and iOS
        /// delivers zeros to a process that may not listen.
        public static let silence: Float = 0.0001

        public var permission: Permission
        public var category = Step.notReached
        public var activation = Step.notReached
        public var engine = Step.notReached
        public var buffers = 0
        /// The loudest sample, from 0 to 1.
        public var peak: Float = 0
        /// While the microphone was open. Nil if it never was.
        public var memory: Memory?

        public init(permission: Permission) {
            self.permission = permission
        }
    }

    public struct Memory: Equatable, Sendable {
        /// Bytes that count against the limit of the process. Nil if iOS does not say.
        public var used: UInt64?
        /// Bytes until iOS ends the process. iOS reports 0 when it does not know.
        public var left: UInt64

        public init(used: UInt64?, left: UInt64) {
            self.used = used
            self.left = left
        }

        fileprivate var text: String {
            "\(used.map(Self.megabytes) ?? "unknown") used, \(left == 0 ? "unknown" : Self.megabytes(left)) left"
        }

        private static func megabytes(_ bytes: UInt64) -> String {
            String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
    }

    public enum Verdict: Equatable, Sendable {
        case records
        case noPermission
        /// iOS refused a step.
        case refused
        /// Every step worked, but no audio came.
        case noAudio
        case onlySilence
    }

    public let recording: Recording
    /// Before the test touched the microphone.
    public let memory: Memory
    /// Whether the app had the microphone on at that moment, which can change the result.
    public let isAppSessionLive: Bool
    /// Such as "iPhone13,2".
    public let device: String
    public let system: String

    public init(
        recording: Recording, memory: Memory, isAppSessionLive: Bool, device: String, system: String
    ) {
        self.recording = recording
        self.memory = memory
        self.isAppSessionLive = isAppSessionLive
        self.device = device
        self.system = system
    }

    public var verdict: Verdict {
        // What was heard counts more than what iOS says about the permission.
        if recording.buffers > 0, recording.peak >= Recording.silence { return .records }
        if recording.permission != .granted { return .noPermission }
        guard recording.engine == .done else { return .refused }
        return recording.buffers == 0 ? .noAudio : .onlySilence
    }

    public var text: String {
        let result =
            switch verdict {
            case .records: "The keyboard can record by itself."
            case .noPermission: "The keyboard has no permission to use the microphone."
            case .refused: "iOS did not let the keyboard record."
            case .noAudio: "The microphone opened, but no audio came."
            case .onlySilence: "Audio came, but it was silent."
            }
        return """
            Keyboard test: \(result)
            Microphone permission: \(recording.permission.rawValue)
            Audio session set up: \(recording.category.text)
            Audio session active: \(recording.activation.text)
            Recording started: \(recording.engine.text)
            Audio buffers: \(recording.buffers)
            Loudest sample (0 to 1): \(String(format: "%.4f", recording.peak))
            App's microphone session: \(isAppSessionLive ? "on" : "off")
            Memory before: \(memory.text)
            Memory while recording: \(recording.memory?.text ?? "not measured")
            \(device), iOS \(system)
            """
    }
}
