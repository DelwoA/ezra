import Foundation
import Testing

@testable import EzraIPC

@Suite(.timeLimit(.minutes(1))) struct DarwinNotificationTests {
    /// A fresh group for each test, because these signals reach every process on the machine.
    private let group = "group.com.example.\(UUID().uuidString)"

    @Test func aPostedSignalArrives() async throws {
        let notification = DarwinNotification(.intentChanged, appGroupID: group)
        let signals = try notification.signals()
        notification.post()
        var iterator = signals.makeAsyncIterator()
        #expect(await iterator.next() != nil)
    }

    @Test func kindsDoNotMix() async throws {
        let status = DarwinNotification(.statusChanged, appGroupID: group)
        let signals = try status.signals()
        let received = Task {
            for await _ in signals { return true }
            return false
        }
        DarwinNotification(.intentChanged, appGroupID: group).post()
        DarwinNotification(.probe, appGroupID: group).post()
        try await Task.sleep(for: .milliseconds(300))
        received.cancel()
        #expect(await !received.value)
    }

    @Test func namesAreDistinctAndBelongToTheAppGroup() {
        let names = DarwinNotification.Kind.allCases.map { DarwinNotification($0, appGroupID: group).name }
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix(group + ".") })
    }
}
