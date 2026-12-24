import EzraAudio
import Foundation
import Observation

/// The app's one session: the microphone, the time limits, and the Live Activity that shows both.
@Observable
final class SessionController {
    private typealias Session = WarmSession<ContinuousClock>
    typealias End = WarmSession<ContinuousClock>.End

    /// When the microphone turns off without another use. Nil while it is off.
    private(set) var expiresAt: Date?
    private(set) var isInUse = false
    /// Why the last session ended. Nil once a new one starts.
    private(set) var lastEnd: End?
    let activity = SessionActivity()

    @ObservationIgnored let source: WarmSource
    @ObservationIgnored private var session: Session!
    /// The session started, was used or ended.
    @ObservationIgnored var onChange: (() -> Void)?

    init(microphone: any AudioSource, timeout: Duration) {
        let (failures, continuation) = AsyncStream.makeStream(
            of: Void.self, bufferingPolicy: .bufferingNewest(1))
        source = WarmSource(microphone) { continuation.yield() }
        session = Session(clock: ContinuousClock(), source: source, timeout: timeout) { [weak self] in
            self?.handle($0)
        }
        Task { [weak self] in
            for await _ in failures {
                // The user may have started a new session since.
                guard let self, !source.isOpen else { continue }
                session.end(.interrupted)
            }
        }
        StopSessionIntent.stop = { [weak self] in self?.end(.stopped) }
    }

    var isActive: Bool { session.isActive }

    var timeout: Duration {
        get { session.timeout }
        set { session.timeout = newValue }
    }

    /// Turns the microphone on without a dictation.
    func start() {
        do { try session.start() } catch { lastEnd = .interrupted }
    }

    func beginUse() throws { try session.beginUse() }
    func endUse() { session.endUse() }
    /// The app works on something else than a recording, and must not be paused.
    func extend() { session.extend() }
    func end(_ reason: End) { session.end(reason) }

    private func handle(_ event: Session.Event) {
        switch event {
        case .changed(let isInUse, let remaining):
            self.isInUse = isInUse
            lastEnd = nil
            let end = Date.now.addingTimeInterval(remaining / .seconds(1))
            expiresAt = end
            activity.show(.init(isListening: isInUse, since: .now, endsAt: end))
        case .ended(let reason):
            isInUse = false
            expiresAt = nil
            lastEnd = reason
            activity.end()
        }
        onChange?()
    }
}
