/// What is true on this iPhone right now. Every tick comes from here, and none is remembered.
public struct SetupFacts: Equatable, Sendable {
    public enum Model: Equatable, Sendable {
        /// There is none, or something stopped it: the download, the preparation or a crash.
        case missing
        case downloading
        /// All files are here, and iOS prepares them for this iPhone's chip.
        case preparing
        case ready
    }

    public enum Microphone: Equatable, Sendable {
        case notAsked
        /// iOS asks only once, so only the Settings app can change this.
        case denied
        case allowed
    }

    public var model: Model
    public var microphone: Microphone
    public var keyboard: KeyboardEvidence

    public init(model: Model, microphone: Microphone, keyboard: KeyboardEvidence) {
        self.model = model
        self.microphone = microphone
        self.keyboard = keyboard
    }

    public enum Gap: Equatable, Sendable {
        case microphone
        case keyboard
        case fullAccess
        case model
        /// Nothing to do but wait. The model is downloading or being prepared.
        case waitingForModel
        /// Full Access may be on. The app knows once the keyboard has opened.
        case unopenedKeyboard
    }

    /// The first thing that keeps dictation from working. Nil when all is ready.
    public var gap: Gap? {
        if microphone != .allowed { return .microphone }
        if !keyboard.isAdded { return .keyboard }
        if keyboard.fullAccess == .off { return .fullAccess }
        switch model {
        case .missing: return .model
        case .downloading, .preparing: return .waitingForModel
        case .ready: return keyboard.fullAccess == .on ? nil : .unopenedKeyboard
        }
    }

    /// True for someone who used the app before it had an introduction: iOS asked for the microphone, and the
    /// keyboard has opened with Full Access. What is missing now is for the home page to say.
    var wasSetUpBefore: Bool { microphone != .notAsked && keyboard.reportedAt != nil }
}
