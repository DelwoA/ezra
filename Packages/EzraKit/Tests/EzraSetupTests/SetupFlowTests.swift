import Foundation
import Testing

@testable import EzraSetup

/// A fresh iPhone, unless the test says otherwise.
func facts(
    _ model: SetupFacts.Model = .missing, _ microphone: SetupFacts.Microphone = .notAsked,
    _ keyboard: KeyboardEvidence = .init(isListed: false)
) -> SetupFacts {
    SetupFacts(model: model, microphone: microphone, keyboard: keyboard)
}

private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let working = KeyboardEvidence(isListed: true, reportedAt: now)
private let added = KeyboardEvidence(isListed: true)

@Suite struct SetupFlowTests {
    /// Goes through the flow and notes each page.
    private func walk(_ flow: SetupFlow, _ facts: SetupFacts) -> [SetupPage] {
        var flow = flow
        var pages: [SetupPage] = []
        while let page = flow.page, pages.count < 10 {
            pages.append(page)
            flow.goOn(facts)
        }
        return pages
    }

    // Bug: a page is skipped although its step is still open, or comes in the wrong order.
    @Test func aNewUserSeesEveryPageInOrder() {
        let flow = SetupFlow(saved: nil, facts: facts())
        #expect(
            walk(flow, facts(.missing, .notAsked, added)) == [.welcome, .model, .microphone, .tryIt, .done])
        #expect(
            walk(flow, facts(.downloading, .notAsked)) == [.welcome, .model, .microphone, .keyboard, .done])
    }

    // Bug: the user is asked for something that is already done.
    @Test func doneStepsAreLeftOut() {
        let flow = SetupFlow(saved: nil, facts: facts())
        #expect(walk(flow, facts(.ready, .allowed, added)) == [.welcome, .tryIt, .done])
    }

    // Bug: someone who gave up on the keyboard is asked to try the keyboard.
    @Test func withoutTheKeyboardThereIsNothingToTry() {
        var flow = SetupFlow(saved: "keyboard", facts: facts())
        flow.goOn(facts())
        #expect(flow.page == .done)
        flow.goOn(facts())
        #expect(flow.page == nil)
    }

    // Bug: the app forgets the page when iOS ends it, as it does when the user switches the microphone on.
    @Test(arguments: SetupPage.allCases) func theFlowResumesOnTheSavedPage(_ page: SetupPage) {
        var flow = SetupFlow(saved: nil, facts: facts())
        flow.open(page)
        #expect(SetupFlow(saved: flow.saved, facts: facts(.missing, .notAsked, added)).page == page)
    }

    // Bug: the introduction starts again at each launch, or after the user lost a permission.
    @Test func aFinishedFlowStaysFinished() {
        var flow = SetupFlow(saved: "done", facts: facts())
        flow.goOn(facts())
        #expect(SetupFlow(saved: flow.saved, facts: facts()).page == nil)
    }

    // Bug: a page that a later version renamed ends the app, or sends the user back to the start.
    @Test func anUnknownPageContinuesWithTheFirstOpenStep() {
        #expect(SetupFlow(saved: "contacts", facts: facts(.ready)).page == .microphone)
    }

    // Bug: the update sends someone through the introduction who has used the app for weeks.
    @Test func whoWasSetUpBeforeGoesHome() {
        #expect(SetupFlow(saved: nil, facts: facts(.ready, .allowed, working)).page == nil)
        // Even if something broke meanwhile. The home page says so.
        let removed = KeyboardEvidence(isListed: false, reportedAt: now)
        #expect(SetupFlow(saved: nil, facts: facts(.missing, .denied, removed)).page == nil)
    }

    // Bug: a new user reads what is new in this version, or somebody who has updated the app in the middle of the
    // introduction, or long after it, never does.
    @Test func onlyWhoeverHasUsedTheAppBeforeHearsWhatIsNew() {
        #expect(SetupFlow(saved: nil, facts: facts()).isFirstLaunch)
        #expect(!SetupFlow(saved: nil, facts: facts(.ready, .allowed, working)).isFirstLaunch)
        #expect(!SetupFlow(saved: "model", facts: facts()).isFirstLaunch)
        #expect(!SetupFlow(saved: "finished", facts: facts()).isFirstLaunch)
        #expect(!SetupFlow(saved: "contacts", facts: facts()).isFirstLaunch)
    }

    // Bug: someone who only added the keyboard before the update never hears about the other steps.
    @Test func whoWasHalfwayStartsWithTheFlow() {
        #expect(SetupFlow(saved: nil, facts: facts(.ready, .notAsked, working)).page == .welcome)
        #expect(SetupFlow(saved: nil, facts: facts(.ready, .allowed, added)).page == .welcome)
    }

    // Bug: the page asks to switch to a keyboard that is no longer there.
    @Test func removingTheKeyboardLeadsBackToItsPage() {
        var flow = SetupFlow(saved: "tryIt", facts: facts(.ready, .allowed, added))
        #expect(flow.page == .tryIt)
        flow.settle(facts(.ready, .allowed))
        #expect(flow.page == .keyboard)
    }

    // Bug: Back skips a step that is done, so the user cannot look at it again, or leaves the flow.
    @Test func backShowsEveryStep() {
        var flow = SetupFlow(saved: "tryIt", facts: facts(.ready, .allowed, working))
        var pages: [SetupPage?] = []
        for _ in 0..<5 {
            flow.goBack()
            pages.append(flow.page)
        }
        #expect(pages == [.keyboard, .microphone, .model, .welcome, .welcome])
    }

    // Bug: a link from the keyboard opens the introduction again for someone who is through.
    @Test func aLinkDoesNotReopenAFinishedFlow() {
        var flow = SetupFlow(saved: "finished", facts: facts())
        flow.open(.model)
        #expect(flow.page == nil)
    }

    // Bug: someone who is set up asks for the introduction and gets only the pages without a tick.
    @Test func whoAsksForItSeesEveryPage() {
        let done = facts(.ready, .allowed, working)
        var flow = SetupFlow(saved: "finished", facts: done)
        flow.startAgain()
        #expect(walk(flow, done) == SetupPage.allCases)
        // Still nothing to try without the keyboard.
        #expect(walk(flow, facts(.ready, .allowed)) == [.welcome, .model, .microphone, .keyboard, .done])
    }

    // Bug: a link from the keyboard leaves the user in the introduction, or throws a new user out of it.
    @Test func onlyASecondLookEndsEarly() {
        var flow = SetupFlow(saved: "finished", facts: facts(.ready, .allowed, working))
        flow.startAgain()
        flow.endSecondLook()
        #expect(flow.page == nil)
        flow = SetupFlow(saved: "microphone", facts: facts())
        flow.endSecondLook()
        #expect(flow.page == .microphone)
    }

    // Bug: iOS ends the app during the second look, and the next start is stuck in the introduction.
    @Test func aSecondLookEndsWithTheApp() {
        let done = facts(.ready, .allowed, working)
        var flow = SetupFlow(saved: "finished", facts: done)
        flow.startAgain()
        flow.goOn(done)
        #expect(flow.page == .model)
        #expect(SetupFlow(saved: flow.saved, facts: done).page == nil)
    }
}

@Suite struct PauseTests {
    private func pause(on page: SetupPage, _ facts: SetupFacts, hasDictated: Bool = false) -> Duration? {
        var flow = SetupFlow(saved: "welcome", facts: facts)
        flow.open(page)
        return flow.pause(facts, hasDictated: hasDictated)
    }

    // Bug: a page goes on although its step is not done, and the user never gets to do it.
    @Test func anOpenStepWaitsForTheUser() {
        #expect(pause(on: .model, facts()) == nil)
        #expect(pause(on: .microphone, facts(.ready, .denied)) == nil)
        #expect(pause(on: .tryIt, facts(.ready, .allowed, working)) == nil)
        #expect(pause(on: .done, facts(.downloading, .allowed, working)) == nil)
    }

    // Bug: the user has to press Next after each tick.
    @Test func aDoneStepGoesOnByItself() {
        #expect(pause(on: .model, facts(.downloading)) != nil)
        #expect(pause(on: .microphone, facts(.missing, .allowed)) != nil)
        #expect(pause(on: .tryIt, facts(.ready, .allowed, working), hasDictated: true) != nil)
        #expect(pause(on: .done, facts(.ready, .allowed, working)) != nil)
    }

    // Bug: Back shows a page for a second, and then the flow runs away again.
    @Test func afterBackNothingMovesByItself() {
        let facts = facts(.downloading, .allowed)
        var flow = SetupFlow(saved: "keyboard", facts: facts)
        flow.goBack()
        #expect(flow.page == .microphone)
        #expect(flow.pause(facts, hasDictated: false) == nil)
        flow.goOn(facts)
        flow.open(.microphone)
        #expect(flow.pause(facts, hasDictated: false) != nil)
    }

    // Bug: every step is ticked already, so the second look runs through the pages by itself.
    @Test func aSecondLookWaitsOnEachTick() {
        let facts = facts(.downloading, .allowed, working)
        var flow = SetupFlow(saved: "finished", facts: facts)
        flow.startAgain()
        flow.goOn(facts)
        #expect(flow.page == .model)
        #expect(flow.pause(facts, hasDictated: false) == nil)
        flow.goOn(facts)
        #expect(flow.page == .microphone)
        #expect(flow.pause(facts, hasDictated: false) == nil)
    }
}
