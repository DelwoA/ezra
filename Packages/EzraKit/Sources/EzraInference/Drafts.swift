import EzraAudio
import Foundation

/// Transcribes the audio that still waits for its cut, again and again, while the user speaks. Each time is a draft, and
/// `LiveText` makes the words of the drafts and of the finished chunks into the text to show.
///
/// Drafts never touch the final text: it is made from the same audio in the same chunks, and gets the model whenever it
/// needs it.
public struct Drafts: Sendable {
    public enum Permission: Equatable, Sendable {
        /// - Parameter isInFront: false while another app is on screen.
        case now(isInFront: Bool)
        /// Not at the moment, for example because the model is still loading or the user has just tapped the tick.
        /// Asked again after `DraftPace.nextQuestion`.
        case later
        /// Not in this dictation any more, so its words end too.
        case never
    }

    public var pace: DraftPace
    /// The same one for every dictation with this model.
    public var health: DraftHealth
    /// Asked before each draft. It must answer at once and never wait for the model, because the final text waits
    /// until the draft has stopped.
    public var permission: @Sendable () async -> Permission
    public var transcribe: @Sendable (PCM16kMono) async throws -> Transcript
    /// Gets the whole text each time it changes, not formatted. Nil comes at most once and last: there are no more words
    /// in this dictation, and the ones on screen will not follow the voice any longer.
    ///
    /// Nothing waits for it, neither a draft nor the final text. So one call can still be under way when the user taps
    /// the tick or X, and whoever shows the words has to check that the dictation still records.
    public var show: @Sendable (String?) async -> Void
    /// Asked after each draft.
    public var heat: @Sendable () -> ProcessInfo.ThermalState

    public init(
        pace: DraftPace = .init(), health: DraftHealth,
        permission: @escaping @Sendable () async -> Permission,
        transcribe: @escaping @Sendable (PCM16kMono) async throws -> Transcript,
        show: @escaping @Sendable (String?) async -> Void,
        heat: @escaping @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    ) {
        self.pace = pace
        self.health = health
        self.permission = permission
        self.transcribe = transcribe
        self.show = show
        self.heat = heat
    }

    /// Drafts are extra work, which must not empty a battery that the user wants to save, or run while iOS is about to
    /// stop apps to cool the iPhone. Before that, `DraftPace` makes them rarer: an iPhone 12 Pro Max is seriously hot
    /// after less than a minute, and words that end then look like a recording that has ended.
    public static func mayRun(at heat: ProcessInfo.ThermalState, isLowPowerMode: Bool) -> Bool {
        !isLowPowerMode && heat.rawValue < ProcessInfo.ThermalState.critical.rawValue
    }
}

extension SpeechChunker.Limits {
    /// The waiting audio can be 28 seconds long, and a draft of all of it takes an iPhone 12 Pro Max up to 2.7 seconds.
    /// So drafts get it in shorter pieces, which are cut at shorter pauses.
    static let pieces: Self = {
        var limits = Self()
        limits.shortest = .seconds(5)
        limits.longest = .seconds(10)
        limits.pause = .milliseconds(300)
        return limits
    }()
}

/// How often drafts run. It has no clock, so that tests need no waiting.
public struct DraftPace: Equatable, Sendable {
    /// A new draft needs at least this much new audio.
    public var newAudio = Duration.seconds(1)
    /// The model then rests for this part of the time that the draft took, and at least for `shortestRest`. A longer
    /// rest keeps the phone cooler, and the words further behind the voice.
    public var restShare = 0.5
    /// The same on a warm or hot iPhone, but only before another look at the same piece. After the last draft of a piece
    /// the newest words wait already, and with a long rest there too they came up to 10 seconds behind the voice.
    public var warmRestShare = 2.0
    public var shortestRest = Duration.milliseconds(300)
    public var nextQuestion = Duration.milliseconds(500)

    /// The microphone delivers about this much at once, so looking more often finds nothing new.
    private static let piece = Duration.milliseconds(100)

    public init() {}

    /// How long it takes until there is enough new audio, which arrives as fast as time passes. Nil if there is.
    func wait(forNewAudio audio: Duration) -> Duration? {
        audio >= newAudio ? nil : max(newAudio - audio, Self.piece)
    }

    /// - Parameter isLast: it was the last draft of its piece.
    func rest(after time: Duration, at heat: ProcessInfo.ThermalState, isLast: Bool) -> Duration {
        let share = heat == .nominal || isLast ? restShare : warmRestShare
        return max(time * share, shortestRest)
    }
}

/// What the drafts of one dictation showed. It has no field for text.
public struct DraftSummary: Equatable, Sendable {
    /// One that ran to its end.
    public struct Draft: Equatable, Sendable {
        /// How much audio it had.
        public var audio: Duration
        public var took: Duration
        public var isInFront: Bool
        /// How long the oldest of its new words had waited: the audio recorded by the time it was done, minus the audio
        /// that the drafts before had reached. No clock is needed, because audio arrives as fast as time passes.
        /// Nil if it brought nothing new, as for a piece that ends before the words on screen.
        public var behind: Duration?
        /// The first look at the audio after a finished chunk. No draft runs during a chunk, so its words are late.
        public var followsChunk: Bool

        public init(
            audio: Duration, took: Duration, isInFront: Bool, behind: Duration?, followsChunk: Bool
        ) {
            self.audio = audio
            self.took = took
            self.isInFront = isInFront
            self.behind = behind
            self.followsChunk = followsChunk
        }
    }

    public var drafts: [Draft] = []
    /// The name and number of each error, and nothing that a system wrote for people to read.
    public var failures: [String] = []
    /// From the moment when the final text needed the model until the running draft had let go of it.
    public var longestStop: Duration?
    /// The same for the tick. Nil if no draft was running then.
    public var stopAtTick: Duration?
    /// Why this dictation and the next ones make no more drafts, or nil if they do.
    public var end: DraftHealth.End?

    public init() {}
}
