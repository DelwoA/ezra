import Foundation
import Testing

@testable import EzraIPC

@Suite struct KeyboardNoticeTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var notice = KeyboardNotice()

    /// The keys come up without a word, whatever state the app is in.
    @Test(arguments: [nil, .needsSetup(nil), .sessionOff, .ready] as [DictationClient.State?])
    mutating func saysNothingAtRest(state: DictationClient.State?) {
        notice.follow(state, now: start)
        #expect(notice.reason == nil)
    }

    @Test(arguments: [DictationClient.State.failed(.noSpeech), .hostSilent])
    mutating func aFailureIsShownOnceAndForFourSeconds(failure: DictationClient.State) {
        notice.follow(.transcribing, now: start)
        notice.follow(failure, now: start)
        #expect(notice.reason == .failure)
        // The keyboard looks again all the time. That must not keep the message up.
        notice.follow(failure, now: start + 3)
        #expect(notice.expire(now: start + 3.9) == nil)
        #expect(notice.expire(now: start + 4) == .failure)
        #expect(notice.reason == nil)
        notice.follow(failure, now: start + 5)
        #expect(notice.reason == nil, "it does not come back")
    }

    @Test mutating func aFailureGoesAwayWhenTheUserTypes() {
        notice.follow(.failed(.interrupted), now: start)
        notice.follow(.sessionOff, now: start + 1)
        #expect(notice.reason == nil)
    }

    @Test mutating func anExplanationSurvivesTheNextLookAtTheState() {
        notice.explain(now: start)
        notice.follow(nil, now: start + 1)
        #expect(notice.reason == .explanation)
        #expect(notice.expire(now: start + 4) == .explanation)
    }

    @Test(arguments: [DictationClient.State.preparing, .recording(since: .distantPast), .transcribing])
    mutating func aDictationClearsEveryMessage(state: DictationClient.State) {
        notice.explain(now: start)
        notice.follow(state, now: start)
        #expect(notice.reason == nil)
    }

    @Test mutating func saysThatTheLimitWasReachedOnceTheTextIsThere() {
        notice.follow(.recording(since: start), now: start)
        // The recording starts with the 0.4 seconds before the tap, so it ends that much early.
        notice.follow(.transcribing, now: start + 299.6)
        #expect(notice.reason == nil)
        notice.follow(.ready, now: start + 303)
        #expect(notice.reason == .limitReached)
        notice.follow(.ready, now: start + 304)
        #expect(notice.expire(now: start + 307) == .limitReached)
        notice.follow(.ready, now: start + 308)
        #expect(notice.reason == nil)
    }

    @Test mutating func aShorterDictationDoesNotMentionTheLimit() {
        notice.follow(.recording(since: start), now: start)
        notice.follow(.transcribing, now: start + 120)
        // A slow transcription must not count as recording time.
        notice.follow(.transcribing, now: start + 400)
        notice.follow(.ready, now: start + 401)
        #expect(notice.reason == nil)
    }

    @Test mutating func waitingTextComesBeforeTheLimit() {
        notice.follow(.recording(since: start), now: start)
        notice.follow(.transcribing, now: start + 300)
        notice.follow(.resultWaiting(mayBeInserted: false), now: start + 301)
        notice.follow(.ready, now: start + 302)
        #expect(notice.reason == nil)
    }

    // Bug: the app answers while the keyboard leaves the screen for it. The message is over before the user is back.
    @Test mutating func whatArrivesDuringATripToTheAppWaitsForTheUser() {
        notice.leaveForApp()
        notice.follow(.failed(.modelMissing), now: start)
        #expect(notice.expire(now: start + 60) == nil)
        #expect(notice.reason == .failure)

        notice.comeBack(now: start + 60)
        notice.follow(.failed(.modelMissing), now: start + 60)
        #expect(notice.expire(now: start + 63.9) == nil)
        #expect(notice.expire(now: start + 64) == .failure)
    }

    // Bug: a message about the dictation before stands there again after the trip.
    @Test mutating func theTripKeepsNothingFromBefore() {
        notice.explain(now: start)
        notice.leaveForApp()
        notice.comeBack(now: start + 1)
        #expect(notice.reason == nil)
    }
}
