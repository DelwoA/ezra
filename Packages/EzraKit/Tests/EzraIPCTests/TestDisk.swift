import Foundation
import Synchronization

@testable import EzraIPC

/// A disk that goes wrong when the test wants it.
final class TestDisk: Sendable {
    struct Crash: Error {}

    private struct Plan {
        var changesUntilCrash: Int?
        var hasCrashed = false
        var isFull = false
        var action: (change: ProtectedDisk.Change, run: @Sendable () -> Void)?
    }
    private let plan = Mutex(Plan())

    var disk: ProtectedDisk {
        ProtectedDisk(willChange: { [self] change in try willChange(change) })
    }

    var hasCrashed: Bool { plan.withLock { $0.hasCrashed } }

    /// The process dies before one of the next changes: 0 is the first one. After that it changes nothing more.
    func crash(after changes: Int) {
        plan.withLock { $0.changesUntilCrash = changes }
    }

    /// Down to the last block: there is room to delete, but not to write, and not even for another name.
    func fill(_ isFull: Bool = true) {
        plan.withLock { $0.isFull = isFull }
    }

    /// Another process acts just before the next change of this kind.
    func before(_ change: ProtectedDisk.Change, run: @escaping @Sendable () -> Void) {
        plan.withLock { $0.action = (change, run) }
    }

    private func willChange(_ change: ProtectedDisk.Change) throws {
        let action = try plan.withLock { plan -> (@Sendable () -> Void)? in
            if plan.hasCrashed || plan.changesUntilCrash == 0 {
                plan.hasCrashed = true
                throw Crash()
            }
            plan.changesUntilCrash = plan.changesUntilCrash.map { $0 - 1 }
            if plan.isFull, [.write, .makeFolder, .move].contains(change) { throw POSIXError(.ENOSPC) }
            guard let action = plan.action, action.change == change else { return nil }
            plan.action = nil
            return action.run
        }
        action?()
    }
}
