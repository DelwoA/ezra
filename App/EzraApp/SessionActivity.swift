import ActivityKit
import Dispatch
import Observation

/// Shows the session on the Lock Screen and in the Dynamic Island. A session works the same without it: if the
/// user turned Live Activities off, or iOS refuses one, the app and the keyboard still show the state.
@Observable
final class SessionActivity {
    /// False if the user turned Live Activities off for this app.
    private(set) var isAllowed = ActivityAuthorizationInfo().areActivitiesEnabled

    /// The activity of the running session. Nil without one, or if iOS refused it.
    @ObservationIgnored private var id: String?
    /// Updates are asynchronous. Each one waits for the one before, so that the last one wins.
    @ObservationIgnored private var work: Task<Void, Never>?

    init() {
        // A crash leaves the activity of the old process on screen, although the microphone is off.
        work = Task { await Self.endAll() }
    }

    func show(_ state: SessionAttributes.ContentState) {
        isAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
        // After this date the activity says that the session is over, in case the app cannot.
        let content = ActivityContent(state: state, staleDate: state.endsAt)
        enqueue { [weak self] in
            guard let self else { return }
            if let id {
                // Finds nothing if the user swiped it away. It then stays away until the next session.
                await Self.update(id, content)
            } else {
                id = try? Activity.request(attributes: SessionAttributes(), content: content).id
            }
        }
    }

    func end() {
        enqueue { [weak self] in
            self?.id = nil
            await Self.endAll()
        }
    }

    private func enqueue(_ step: @escaping () async -> Void) {
        let previous = work
        work = Task {
            await previous?.value
            await step()
        }
    }

    nonisolated private static func update(
        _ id: String, _ content: ActivityContent<SessionAttributes.ContentState>
    ) async {
        for activity in Activity<SessionAttributes>.activities where activity.id == id {
            await activity.update(content)
        }
    }

    nonisolated static func endAll() async {
        for activity in Activity<SessionAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// iOS ends the process as soon as its delegate returns, so this waits, but not for long.
    static func endAllBeforeTermination() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await endAll()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }
}
