import Foundation

/// The sheet that says that a dictation has stopped, or could not start: which case it shows, which buttons it has, and what
/// a tap on each does. The keyboard only draws it and carries out what `tap` returns.
///
/// No single tap loses a recording or a text, and neither does a second one in the same place.
public struct StoppedSheet: Equatable, Sendable {
    public enum Title: Equatable, Sendable {
        case recordingStopped
        case textInserted
        case notSaved
        case notRecording
        case notRecordingYet
        case textIsReady
        case throwItAway
    }

    /// The lines below the title. A length is nil if the files do not say it.
    public enum Fact: Equatable, Sendable {
        /// `isLast`: it is not of a dictation that the user has just tried to start.
        case saved(length: TimeInterval?, isLast: Bool)
        /// Without a promise that it is saved.
        case recording(length: TimeInterval?)
        case beginning(StoppedDictation.Beginning?)
        case sayItAgain
        case noMicrophone(StatusRecord.Failure)
        case stopped(at: TimeInterval?)
        case fromLastDictation
        case lastTextWaits
        case mayBeInserted
        case textOfLastDictation
        case firstPart(TimeInterval)
    }

    /// The words of the dictation.
    public enum Words: Equatable, Sendable {
        /// The last ones that were heard. `isIntroduced`: they are all that is left of a part, and a line says so.
        case heard(isIntroduced: Bool)
        /// The first ones of the text that waits.
        case waitingText
        /// The last ones of the text in the field.
        case insertedText
    }

    public enum Dock: Equatable, Sendable {
        /// Throw away, Later, and beside them that the app writes.
        case writing
        /// Throw away, Later and the main button.
        case full(Main)
        /// Throw away, and Later as the main button. No button may promise to open the app, or a text without a model.
        case byHand
        /// Close and Start again.
        case lost
        /// Close and Try again.
        case failed
        /// Keep, where Throw away was before, and then Throw away.
        case question
        /// No button. The first touch closes the sheet.
        case none
    }

    public enum Main: Equatable, Sendable {
        case getText(opensApp: Bool)
        case insert
    }

    public enum Place: CaseIterable, Sendable {
        case left
        case second
        case main
        /// The gesture of VoiceOver that leaves a sheet.
        case escape
        case elsewhere
    }

    public enum Action: Equatable, Sendable {
        case getText
        case insert
        case putAside
        case throwAway
        /// Nothing is thrown away. What has arrived since the question may come in now.
        case keep
        case startAgain
        case close
    }

    public struct Page: Equatable, Sendable {
        public enum Subject: Equatable, Sendable {
            case dictation(StoppedDictation)
            /// The text went into the field by itself.
            case inserted(length: TimeInterval?)
            /// The host in the keyboard got no microphone.
            case noMicrophone(StatusRecord.Failure)
        }

        public fileprivate(set) var subject: Subject
        /// The user has tapped the microphone, and has to know first that nobody listens.
        public fileprivate(set) var isAfterMicrophone = false
        /// "Throw it away?"
        public fileprivate(set) var isAsking = false

        fileprivate var requestId: UUID? {
            if case .dictation(let dictation) = subject { dictation.requestId } else { nil }
        }
    }

    /// Touches are ignored for so long after the buttons have changed. A finger can be on its way to the check mark.
    public static let pause: TimeInterval = 0.5
    /// The error haptic, until the screen is touched.
    public static let alarmCount = 3
    public static let alarmPause: TimeInterval = 0.7

    /// Nil while the sheet is closed.
    public private(set) var page: Page?
    private var changedAt = Date.distantPast
    /// This keyboard has said that it listens. So the user may still be speaking.
    private var saidThatItListens = false
    /// The user waits for the microphone, and looks at the sheet.
    private var isStarting = false

    public init() {}

    /// Call when the keyboard comes on screen.
    public mutating func appear() { self = Self() }

    /// Call after every look at the files. Returns true if the user believes that the keyboard still listens, and has to
    /// be told now.
    public mutating func follow(
        _ state: DictationClient.State, _ stopped: StoppedDictation?, now: Date
    ) -> Bool {
        if case .recording = state { saidThatItListens = true }
        let old = page
        page = nextPage(state, stopped)
        isStarting = state == .preparing
        if page?.dock != old?.dock || page?.requestId != old?.requestId { changedAt = now }
        guard old == nil, let stopped, page != nil, stopped.isUnasked else { return false }
        return endBelief()
    }

    /// Whether the user believes that somebody listens. The answer is yes only once.
    private mutating func endBelief() -> Bool {
        defer { saidThatItListens = false }
        return saidThatItListens
    }

    private func nextPage(_ state: DictationClient.State, _ stopped: StoppedDictation?) -> Page? {
        switch page?.subject {
        // Not even if a dictation has stopped: iOS can report the text while it is typed, and until that is done it still
        // counts as one that waits.
        case .inserted where !state.isInProgress: return page
        case .dictation(let shown) where shown.requestId == stopped?.requestId:
            guard var page, let stopped else { return nil }
            // A question that changes under the finger is none. What has arrived waits for the answer.
            if !page.isAsking { page.subject = .dictation(stopped) }
            return page
        case .noMicrophone(let failure) where state == .failed(failure): return page
        default:
            // Only in answer to a tap. A keyboard that has just come says it above the keys.
            if case .failed(let failure) = state, failure.isOfMicrophone, isStarting {
                return Page(subject: .noMicrophone(failure))
            }
            guard let stopped, !stopped.isPutAside else { return nil }
            // A text that waits is offered above the keys, where it is in nobody's way.
            if case .text = stopped.stage { return nil }
            return Page(subject: .dictation(stopped))
        }
    }

    /// The user has tapped the microphone, or the line above the keys.
    public mutating func open(_ stopped: StoppedDictation, isAfterMicrophone: Bool, now: Date) {
        page = Page(subject: .dictation(stopped), isAfterMicrophone: isAfterMicrophone)
        changedAt = now
    }

    /// The text went into the field.
    ///
    /// - Parameter isNews: whether the user may not know yet that the recording ended early. The sheet then says so and
    ///   waits for a touch.
    /// - Returns: true if the user has to be told now, as with `follow`. Of a short recording, the text can be there before
    ///   anybody has noticed that no sound comes any more.
    public mutating func inserted(isNews: Bool, length: TimeInterval?, now: Date) -> Bool {
        page = isNews ? Page(subject: .inserted(length: length)) : nil
        changedAt = now
        return isNews && endBelief()
    }

    /// Whether a touch counts now. Also for the listening sheet, which takes this place again if sound comes back.
    public func accepts(now: Date) -> Bool {
        // Not negative, or a clock that was set back would block every button.
        abs(now.timeIntervalSince(changedAt)) >= Self.pause
    }

    /// Whether a text that has just arrived may go into the field. Not while the user is asked whether to throw it away.
    public var letsTextIn: Bool { page?.isAsking != true }

    /// Carries out what only needs the files, and returns what was done. The rest is for the keyboard: to open the app, to
    /// type, to start again, and to look at the files. Nil if nothing was done. The page may have changed all the same.
    public mutating func tap(_ place: Place, of client: DictationClient, now: Date) -> Action? {
        let action = tap(place, now: now)
        switch action {
        case .putAside: client.putAside(now: now)
        case .throwAway:
            // If nothing is left to throw away, the user does not want to hear of it either.
            if !client.throwAway(now: now) { client.dismissFailure(now: now) }
        case .close, .startAgain: client.dismissFailure(now: now)
        case .getText, .insert, .keep, nil: break
        }
        return action
    }

    mutating func tap(_ place: Place, now: Date) -> Action? {
        guard let page, accepts(now: now) else { return nil }
        let action = Self.action(of: place, in: page.dock)
        switch action {
        case .ask, .answer(.keep):
            self.page?.isAsking = action == .ask
            changedAt = now
        case .answer(.getText), .answer(.insert), nil: break
        case .answer:
            self.page = nil
            // "Start again" brings the listening sheet, with its check mark in the same place.
            changedAt = now
        }
        guard case .answer(let answer) = action else { return nil }
        return answer
    }

    private enum Tap: Equatable {
        case ask
        case answer(Action)
    }

    private static func action(of place: Place, in dock: Dock) -> Tap? {
        switch (dock, place) {
        case (.none, _): .answer(.close)
        case (_, .elsewhere): nil
        case (.question, .left), (.question, .escape): .answer(.keep)
        case (.question, .main): .answer(.throwAway)
        case (.question, .second): nil
        case (.lost, .left), (.lost, .escape), (.failed, .left), (.failed, .escape): .answer(.close)
        case (.lost, .main), (.failed, .main): .answer(.startAgain)
        case (.lost, .second), (.failed, .second): nil
        case (.writing, .left), (.full, .left), (.byHand, .left): .ask
        case (.writing, .second), (.full, .second), (.byHand, .main): .answer(.putAside)
        case (.writing, .escape), (.full, .escape), (.byHand, .escape): .answer(.putAside)
        case (.full(.getText), .main): .answer(.getText)
        case (.full(.insert), .main): .answer(.insert)
        case (.writing, .main), (.byHand, .second): nil
        }
    }
}

// MARK: What stands where

extension StoppedSheet.Page {
    public var dock: StoppedSheet.Dock {
        if case .noMicrophone = subject { return .failed }
        guard case .dictation(let dictation) = subject else { return .none }
        if isAsking { return .question }
        return switch dictation.stage {
        case .writing: .writing
        case .recording(.ask): .full(.getText(opensApp: false))
        case .recording(.openApp): .full(.getText(opensApp: true))
        case .recording(.onlyByHand), .recording(.needsModel): .byHand
        case .lost: .lost
        case .text: .full(.insert)
        }
    }

    public var title: StoppedSheet.Title {
        if case .noMicrophone = subject { return .notRecording }
        guard case .dictation(let dictation) = subject else { return .textInserted }
        if isAsking { return .throwItAway }
        if isAfterMicrophone { return .notRecordingYet }
        return switch dictation.stage {
        case .writing, .recording: .recordingStopped
        case .lost: .notSaved
        case .text: .textIsReady
        }
    }

    public var fact: StoppedSheet.Fact {
        switch subject {
        case .inserted(let length): .stopped(at: length)
        case .noMicrophone(let failure): .noMicrophone(failure)
        case .dictation(let dictation): fact(of: dictation)
        }
    }

    private func fact(of dictation: StoppedDictation) -> StoppedSheet.Fact {
        switch (dictation.stage, dictation.saved) {
        case (.text(let mayBeInserted), _):
            if isAsking { return .textOfLastDictation }
            // The most important thing to know before a tap on Insert.
            if mayBeInserted { return .mayBeInserted }
            return isAfterMicrophone ? .lastTextWaits : .fromLastDictation
        case (.lost, _): return .sayItAgain
        case (_, .beginning(let part)):
            guard isAsking else { return .beginning(part) }
            return part.map { .firstPart($0.saved) } ?? .recording(length: nil)
        case (_, .unknown): return .recording(length: dictation.length)
        case (_, .everything):
            return isAsking
                ? .recording(length: dictation.length)
                : .saved(length: dictation.length, isLast: isAfterMicrophone)
        }
    }

    /// What the user has to open the app for. A line says it.
    public enum Errand: Equatable, Sendable {
        case text
        case model
    }

    public var errand: Errand? {
        guard dock == .byHand, case .dictation(let dictation) = subject else { return nil }
        return dictation.stage == .recording(.needsModel) ? .model : .text
    }

    public var words: StoppedSheet.Words {
        if case .noMicrophone = subject { return .heard(isIntroduced: false) }
        guard case .dictation(let dictation) = subject else { return .insertedText }
        return switch (dictation.stage, dictation.saved) {
        case (.text, _): .waitingText
        case (.lost, _): .heard(isIntroduced: true)
        case (_, .beginning): .heard(isIntroduced: !isAsking)
        case (_, .everything), (_, .unknown): .heard(isIntroduced: false)
        }
    }
}
