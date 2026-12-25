import CoreHaptics
import EzraIPC

/// Plays the taps of the keys on an engine of its own, as Apple's keyboard does.
///
/// UIKit's generators cannot play Apple's taps. They also share one engine, which can stay asleep after the keyboard
/// has moved from one app to another.
final class KeyTaps {
    typealias Tap = KeyboardFeedback.Tap

    /// Nil until the first start, and on hardware that cannot be felt, such as an iPad.
    private var engine: CHHapticEngine?
    private var players: [Tap: any CHHapticPatternPlayer] = [:]
    private var isStarting = false
    /// The last tap that found the engine asleep.
    private var missed: Tap?

    /// Does not wait for the engine, so that the keyboard appears at once.
    func start(with taps: Set<Tap>) {
        guard !taps.isEmpty else { return }
        engine = engine ?? makeEngine()
        for tap in taps { _ = player(for: tap) }
        start()
    }

    func stop() {
        missed = nil
        engine?.stop()
    }

    /// iOS stops the engine for reasons of its own, and an earlier `stop()` may end after the next start. So only
    /// playing shows whether it runs. If it does not, it starts again and the tap comes a moment later.
    func play(_ tap: Tap) {
        guard !tryToPlay(tap) else { return }
        players = [:]
        missed = tap
        start()
    }

    private func start() {
        engine = engine ?? makeEngine()
        guard !isStarting, let engine else { return }
        isStarting = true
        engine.start { @Sendable [weak self] error in
            let runs = error == nil
            Task { @MainActor in self?.started(runs) }
        }
    }

    private func started(_ runs: Bool) {
        isStarting = false
        let tap = missed
        missed = nil
        if runs, let tap { _ = tryToPlay(tap) }
    }

    private func tryToPlay(_ tap: Tap) -> Bool {
        guard let player = player(for: tap) else { return false }
        return (try? player.start(atTime: CHHapticTimeImmediate)) != nil
    }

    private func player(for tap: Tap) -> (any CHHapticPatternPlayer)? {
        if let player = players[tap] { return player }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(tap.intensity)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(tap.sharpness)),
            ],
            relativeTime: 0)
        guard let pattern = try? CHHapticPattern(events: [event], parameters: []) else { return nil }
        let player = try? engine?.makePlayer(with: pattern)
        players[tap] = player
        return player
    }

    private func makeEngine() -> CHHapticEngine? {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, let engine = try? CHHapticEngine()
        else {
            return nil
        }
        // Without this, it would take part in the sound of the app.
        engine.playsHapticsOnly = true
        // The keyboard can be on screen for a long time without a touch.
        engine.isAutoShutdownEnabled = true
        // After a failure of iOS's own service, every player is dead. The next tap makes new ones.
        engine.resetHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.players = [:] }
        }
        return engine
    }
}
