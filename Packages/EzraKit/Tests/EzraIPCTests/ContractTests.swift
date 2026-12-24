import EzraIPC
import Foundation
import Testing

@Suite struct IntentTests {
    private let created = Date(timeIntervalSinceReferenceDate: 0)

    private func intent(_ desired: IntentRecord.Desired, seq: Int = 1) -> IntentRecord {
        IntentRecord(
            requestId: UUID(), seq: seq, desired: desired, createdAt: created,
            expiresAt: created.addingTimeInterval(2))
    }

    @Test func aLateHostMustNotStartRecording() {
        #expect(intent(.record).isActionable(at: created.addingTimeInterval(1.9)))
        #expect(!intent(.record).isActionable(at: created.addingTimeInterval(2)))
    }

    @Test(arguments: [IntentRecord.Desired.finish, .cancel])
    func stoppingNeverExpires(desired: IntentRecord.Desired) {
        #expect(intent(desired).isActionable(at: created.addingTimeInterval(3_600)))
    }

    @Test func acknowledgementNeedsTheSameRequestAndStep() {
        let intent = intent(.finish, seq: 2)
        var status = StatusRecord(hostLaunchId: UUID(), updatedAt: created, setup: .ready)
        #expect(!status.acknowledges(intent))
        status.requestId = intent.requestId
        status.ackedSeq = 1
        #expect(!status.acknowledges(intent), "the host has only seen the start")
        status.ackedSeq = 2
        #expect(status.acknowledges(intent))
        status.requestId = UUID()
        #expect(!status.acknowledges(intent))
    }
}

@Suite struct HostRelaunchTests {
    private let now = Date(timeIntervalSinceReferenceDate: 100)

    private func status(_ phase: StatusRecord.Phase) -> StatusRecord {
        StatusRecord(
            hostLaunchId: UUID(), updatedAt: .distantPast, requestId: UUID(), ackedSeq: 1, phase: phase,
            setup: .ready, sessionExpiresAt: .distantFuture)
    }

    @Test(arguments: [StatusRecord.Phase.preparing, .recording, .transcribing])
    func unfinishedWorkFails(phase: StatusRecord.Phase) {
        let old = status(phase)
        let launch = UUID()
        let new = old.afterRelaunch(hostLaunchId: launch, hasSound: false, at: now)
        #expect(new.phase == .failed)
        #expect(new.error == .hostRestarted)
        #expect(new.requestId == old.requestId, "the keyboard must see which request failed")
        #expect(new.hostLaunchId == launch)
        #expect(new.updatedAt == now)
        #expect(new.sessionExpiresAt == nil, "the microphone stopped with the old process")
        #expect(new.canRecord == false)
    }

    @Test(arguments: [StatusRecord.Phase.idle, .ready, .cancelled, .failed])
    func finishedWorkKeepsItsOutcome(phase: StatusRecord.Phase) {
        let new = status(phase).afterRelaunch(hostLaunchId: UUID(), hasSound: false, at: now)
        #expect(new.phase == phase)
        #expect(new.error == nil)
        #expect(new.sessionExpiresAt == nil)
    }

    @Test func theSameProcessKeepsItsWork() {
        let old = status(.recording)
        #expect(old.afterRelaunch(hostLaunchId: old.hostLaunchId, hasSound: false, at: now) == old)
    }
}

@Suite struct DeliveryTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let id = UUID()

    private func decide(
        age: TimeInterval = 1, keepUntil: Date? = nil, askedBefore: TimeInterval = 1,
        receipt: ReceiptRecord? = nil, isSameField: Bool = true
    ) -> DeliveryDecision {
        let result = ResultRecord(
            requestId: id, text: "Hi", completedAt: now.addingTimeInterval(-age), keepUntil: keepUntil)
        return .decide(
            result: result, receipt: receipt, isSameField: isSameField,
            askedAt: now.addingTimeInterval(-askedBefore), now: now)
    }

    @Test func insertsAFreshResultInTheSameField() {
        #expect(decide() == .insertAutomatically)
    }

    @Test func offersInAnotherField() {
        #expect(decide(isSameField: false) == .offer(mayBeInserted: false))
    }

    @Test(arguments: [true, false])
    func neverRepeatsAnInsertionThatMayHaveHappened(isSameField: Bool) {
        let claimed = ReceiptRecord(requestId: id, claimedAt: now)
        #expect(decide(receipt: claimed, isSameField: isSameField) == .offer(mayBeInserted: true))
    }

    @Test(arguments: [true, false])
    func doesNothingAfterDelivery(isSameField: Bool) {
        let delivered = ReceiptRecord(requestId: id, claimedAt: now, deliveredAt: now)
        #expect(decide(receipt: delivered, isSameField: isSameField) == .nothing)
    }

    @Test func expiresAfterTenMinutes() {
        #expect(decide(age: 599) == .insertAutomatically)
        #expect(decide(age: 600) == .nothing)
        #expect(decide(age: 600, receipt: ReceiptRecord(requestId: id, claimedAt: now)) == .nothing)
    }

    @Test func aClockThatMovedBackDoesNotKeepAResultForever() {
        #expect(decide(age: -30) == .insertAutomatically)
        #expect(decide(age: -600) == .nothing)
    }

    // Bug: a text that is written long after the cut is gone at once, or a wrong date keeps one for good.
    @Test(arguments: [(-60, 10), (1, 10), (60, 60), (1_440, 1_440), (525_600, 1_440)] as [(Double, Double)])
    func keepUntilGivesTenMinutesAtLeastAndADayAtMost(minutes: Double, expected: Double) {
        let result = ResultRecord(
            requestId: id, text: "Hi", completedAt: now, keepUntil: now.addingTimeInterval(minutes * 60))
        let lifetime = expected * 60
        #expect(result.expiresAt == now.addingTimeInterval(lifetime))
        // The clock can also move back.
        for distance in [lifetime, -lifetime] {
            #expect(!result.isExpired(at: now.addingTimeInterval(distance * 0.99)))
            #expect(result.isExpired(at: now.addingTimeInterval(distance)))
        }
    }

    // Bug: the text of a cut recording comes long after it and goes in by itself, while the user does something else.
    @Test(arguments: [(599, true), (600, false), (2_400, false), (-599, true), (-600, false)])
    func aLateTextOfACutRecordingIsOnlyOffered(askedBefore: TimeInterval, isInserted: Bool) {
        // Written a second ago, so nothing but the time of the request says that it is late.
        let keepUntil = now.addingTimeInterval(60 * 60)
        #expect(
            decide(keepUntil: keepUntil, askedBefore: askedBefore)
                == (isInserted ? .insertAutomatically : .offer(mayBeInserted: false)))
        #expect(decide(askedBefore: askedBefore) == .insertAutomatically, "any other text")
    }

    @Test func doesNothingWithoutAResult() {
        #expect(
            DeliveryDecision.decide(result: nil, receipt: nil, isSameField: true, askedAt: now, now: now)
                == .nothing)
    }
}
