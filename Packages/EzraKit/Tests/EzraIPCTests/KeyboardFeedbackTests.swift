import Testing

@testable import EzraIPC

@Suite struct KeyboardFeedbackTests {
    typealias Event = KeyboardFeedback.Event
    typealias Tap = KeyboardFeedback.Tap
    typealias Strength = KeyboardOptions.HapticStrength

    /// The patterns of iOS's own keyboard, from iOS 27.
    private static let apple: [(Event, Tap)] = [
        (.letter, Tap(intensity: 0.51, sharpness: 0.31)),
        (.space, Tap(intensity: 0.43, sharpness: 0.64)),
        (.functionKey, Tap(intensity: 0.49, sharpness: 0.229)),
        (.delete, Tap(intensity: 0.45, sharpness: 0.313)),
        (.deleteRepeat, Tap(intensity: 0.35, sharpness: 0.313)),
        (.deleteWord, Tap(intensity: 0.4, sharpness: 0.313)),
    ]
    /// Of Ezra's own buttons, those that are on screen together or follow each other.
    private static let buttons: [Event] = [.recordingStart, .recordingDone, .cancel, .undo, .failed]

    private func tap(_ event: Event, _ strength: Strength = .standard) throws -> Tap {
        guard case .tap(let tap) = KeyboardFeedback(strength: strength).haptic(for: event) else {
            throw NotATap(event: event)
        }
        return tap
    }

    private struct NotATap: Error { let event: Event }

    /// Two feels that a finger can tell apart: another kind, or clearly stronger.
    private func areDistinct(_ one: KeyboardFeedback.Haptic?, _ other: KeyboardFeedback.Haptic?) -> Bool {
        if case .impact(let style, let a) = one, case .impact(style, let b) = other {
            return abs(a - b) > 0.19
        }
        return one != other
    }

    /// Catches a key that no longer feels as it does on Apple's keyboard, which is what Standard promises.
    @Test(arguments: apple)
    func theKeysFeelLikeApples(event: Event, expected: Tap) throws {
        #expect(try tap(event) == expected)
    }

    /// Catches steps in the wrong order, a setting that changes nothing for one of the keys, or one that makes it a
    /// different tap instead of a harder one. And a tap that is not ready before the finger lands.
    @Test(arguments: apple.map(\.0))
    func theStrengthChangesOnlyHowHardATapIs(event: Event) throws {
        let taps = try Strength.allCases.map { strength in
            let tap = try tap(event, strength)
            #expect(KeyboardFeedback(strength: strength).taps.contains(tap))
            return tap
        }
        #expect(Strength.allCases == [.subtle, .standard, .crisp])
        #expect(taps[0].intensity < taps[1].intensity && taps[1].intensity < taps[2].intensity)
        #expect(Set(taps.map(\.sharpness)).count == 1)
        #expect(taps.allSatisfy { (0.2...1).contains($0.intensity) })
    }

    /// Catches a new event that forgets the switch, and an engine that is kept awake for nothing.
    @Test func offIsSilent() {
        let feedback = KeyboardFeedback(isEnabled: false, strength: .crisp)
        #expect(Event.allCases.allSatisfy { feedback.haptic(for: $0) == nil })
        #expect(Event.allCases.allSatisfy { feedback.generatorsToPrepare(after: $0).isEmpty })
        #expect(feedback.generatorsToPrepare(after: nil).isEmpty)
        #expect(feedback.taps.isEmpty)
    }

    /// Catches a change that makes the check mark feel like the X, or the microphone like a key.
    @Test(arguments: Strength.allCases)
    func ezrasOwnButtonsFeelDifferent(strength: Strength) {
        let feedback = KeyboardFeedback(strength: strength)
        for (index, one) in Self.buttons.enumerated() {
            for other in Self.buttons.dropFirst(index + 1) + Self.apple.map(\.0) {
                #expect(
                    areDistinct(feedback.haptic(for: one), feedback.haptic(for: other)), "\(one), \(other)")
            }
        }
    }

    /// Catches a generator that is still asleep when its moment comes, so that the feedback is late. The one for
    /// Undo was never woken.
    @Test(
        arguments: [
            (nil, .recordingStart), (.letter, .recordingStart), (.space, .recordingStart),
            (.functionKey, .recordingStart), (.delete, .recordingStart), (.deleteRepeat, .recordingStart),
            (.deleteWord, .recordingStart), (.space, .trackpad), (.letter, .menuOpened),
            (.functionKey, .menuOpened), (.letter, .menuItem), (.menuOpened, .menuItem),
            (.menuItem, .menuItem), (.recordingStart, .threshold), (.recordingStart, .recordingDone),
            (.recordingStart, .cancel), (.recordingStart, .failed), (.threshold, .threshold),
            (.threshold, .recordingDone), (.threshold, .cancel), (.recordingDone, .inserted),
            (.recordingDone, .failed), (.cancel, .recordingStart), (.inserted, .undo), (.undo, .failed),
            (.functionKey, .clipInserted), (.functionKey, .clipsErased), (.clipInserted, .clipInserted),
            (.clipInserted, .recordingStart), (.clipsErased, .recordingStart), (.menuOpened, .recordingStart),
            (.menuItem, .recordingStart), (.inserted, .recordingStart), (.undo, .recordingStart),
        ] as [(Event?, Event)])
    func whatComesNextIsAwake(event: Event?, next: Event) throws {
        let feedback = KeyboardFeedback()
        let generator = try #require(feedback.haptic(for: next)?.generator)
        #expect(feedback.generatorsToPrepare(after: event).contains(generator))
    }
}
