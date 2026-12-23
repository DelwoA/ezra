import EzraIPC
import Foundation
import Observation

/// The app's side of the shared folder: what the keyboard last told us, and what it can read about us.
@Observable
final class KeyboardLink {
    enum Presence: Equatable {
        /// This build cannot open the App Group, as in an unsigned build.
        case noSharedFolder
        /// The keyboard has not run with Full Access yet.
        case notSeen
        case lastSeen(Date)
        case unreadable
    }

    private(set) var presence: Presence = .notSeen
    @ObservationIgnored private let store: HostStore?
    @ObservationIgnored private let launchID = UUID()

    init(appGroupID: String) {
        store = IPCLocation.directory(appGroupID: appGroupID).map(HostStore.init)
        refresh()
    }

    func refresh() {
        guard let store else {
            presence = .noSharedFolder
            return
        }
        do {
            presence = try store.readKeyboardSeen().map { .lastSeen($0.lastSeenAt) } ?? .notSeen
        } catch {
            presence = .unreadable
        }
    }

    /// Best effort: the keyboard treats a missing status as an app that is not running.
    func publish(setup: StatusRecord.Setup, hapticsEnabled: Bool) {
        guard let store else { return }
        let now = Date.now
        var status =
            (try? store.readStatus())?.afterRelaunch(hostLaunchId: launchID, at: now)
            ?? StatusRecord(hostLaunchId: launchID, updatedAt: now, setup: setup)
        status.updatedAt = now
        status.setup = setup
        status.hapticsEnabled = hapticsEnabled
        try? store.writeStatus(status)
    }
}
