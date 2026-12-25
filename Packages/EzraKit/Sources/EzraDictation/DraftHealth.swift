import Synchronization

/// Finds out whether this iPhone can make drafts with this model, and ends them if it cannot.
///
/// The app keeps one for as long as it uses a model and gives it to every dictation, so that many short dictations are
/// judged like one long one. All of them share it instead of handing on a copy: after X a draft can end when the next
/// dictation has begun, and it must count there too.
public final class DraftHealth: Sendable {
    public enum End: Equatable, Sendable {
        case slow
        case slowToStop
        /// The name and number of the last error, and nothing that a system wrote for people to read.
        case failing(String)
    }

    private struct State {
        var end: End?
        var badInARow = 0
    }

    /// One bad draft can be bad luck, for example at the moment when the user leaves the app.
    private static let limit = 2

    private let longestDraft: Duration
    private let longestStop: Duration
    private let state = Mutex(State())

    public convenience init() {
        self.init(longestDraft: .seconds(3), longestStop: .milliseconds(300))
    }

    /// For tests, which do not want to wait for seconds.
    init(longestDraft: Duration, longestStop: Duration) {
        self.longestDraft = longestDraft
        self.longestStop = longestStop
    }

    /// Why there are no more drafts with this model, or nil if there are.
    public var end: End? { state.withLock { $0.end } }

    /// A draft that was cancelled early says nothing. One that was cancelled late was slow, and on a slow iPhone no
    /// draft of a short dictation ever gets to its end.
    func draftRan(for time: Duration, wasCancelled: Bool) {
        if time > longestDraft {
            draftWasBad(.slow)
        } else if !wasCancelled {
            state.withLock { $0.badInARow = 0 }
        }
    }

    func draftFailed(_ error: any Error) { draftWasBad(.failing(nameAndNumber(of: error))) }

    /// The final text waited for this, so once is enough.
    func draftStopped(after time: Duration) {
        guard time > longestStop else { return }
        state.withLock { $0.end = $0.end ?? .slowToStop }
    }

    private func draftWasBad(_ reason: End) {
        state.withLock {
            $0.badInARow += 1
            if $0.badInARow >= Self.limit { $0.end = $0.end ?? reason }
        }
    }
}
