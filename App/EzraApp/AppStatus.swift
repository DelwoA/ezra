import EzraIPC
import Foundation

/// What the status screen shows. M1 replaces the screen with onboarding.
struct AppStatus {
    enum Keyboard: Equatable {
        /// This build cannot open the App Group, as in an unsigned Simulator build.
        case noSharedFolder
        /// The keyboard has not run with Full Access yet.
        case notSeen
        case lastSeen(Date)
        case unreadable
    }

    let identity: AppIdentity
    let keyboard: Keyboard

    static func current() throws(AppIdentity.ReadError) -> AppStatus {
        let identity = try AppIdentity()
        return AppStatus(identity: identity, keyboard: keyboard(appGroupID: identity.appGroupID))
    }

    private static func keyboard(appGroupID: String) -> Keyboard {
        guard let directory = IPCLocation.directory(appGroupID: appGroupID) else { return .noSharedFolder }
        do {
            let seen = try HostStore(directory: directory).readKeyboardSeen()
            return seen.map { .lastSeen($0.lastSeenAt) } ?? .notSeen
        } catch {
            return .unreadable
        }
    }
}
