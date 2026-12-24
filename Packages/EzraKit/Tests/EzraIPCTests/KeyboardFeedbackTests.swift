import Testing

@testable import EzraIPC

@Suite struct KeyboardFeedbackTests {
    typealias Event = KeyboardFeedback.Event
    private static let keys: [Event] = [.letter, .functionKey, .delete, .deleteRepeat]

    private func intensity(_ event: Event, _ strength: KeyboardOptions.HapticStrength) throws -> Double {
        let haptic = KeyboardFeedback(strength: strength).haptic(for: event)
        guard case .impact(_, let intensity) = haptic else {
            Issue.record("\(event) has no strength")
            return 0
        }
        return intensity
    }

    /// Two feels that a finger can tell apart: another kind, or clearly stronger.
    private func areDistinct(_ one: KeyboardFeedback.Haptic?, _ other: KeyboardFeedback.Haptic?) -> Bool {
        if case .impact(let style, let a) = one, case .impact(style, let b) = other {
            return abs(a - b) > 0.19
        }
        return one != other
    }

    /// Catches an event that nobody feels, at any strength.
    @Test(arguments: KeyboardOptions.HapticStrength.allCases)
    func everyEventIsFelt(strength: KeyboardOptions.HapticStrength) {
        let feedback = KeyboardFeedback(strength: strength)
        for event in Event.allCases {
            #expect(feedback.haptic(for: event) != nil, "\(event)")
            if case .impact(_, let intensity) = feedback.haptic(for: event) {
                #expect((0.5...1).contains(intensity), "\(event)")
            }
        }
    }

    /// Catches a new event that forgets the switch, and generators that are kept awake for nothing.
    @Test func offIsSilent() {
        let feedback = KeyboardFeedback(isEnabled: false, strength: .crisp)
        #expect(Event.allCases.allSatisfy { feedback.haptic(for: $0) == nil })
        #expect(Event.allCases.allSatisfy { feedback.generatorsToPrepare(after: $0).isEmpty })
        #expect(feedback.generatorsToPrepare(after: nil).isEmpty)
    }

    /// Catches steps in the wrong order, and a setting that changes nothing for one of the keys.
    @Test(arguments: keys + [.menuOpened, .menuChosen, .menuCancelled])
    func theStepsGetStronger(event: Event) throws {
        let subtle = try intensity(event, .subtle)
        let standard = try intensity(event, .standard)
        let crisp = try intensity(event, .crisp)
        #expect(subtle < standard)
        #expect(standard < crisp)
    }

    /// Catches a change that makes a delete feel like a letter, or the check mark like the X.
    @Test func eachKindOfPressFeelsDifferent() {
        let feedback = KeyboardFeedback()
        let events = Self.keys + [.recordingStart, .recordingDone, .cancel, .failed]
        for (index, one) in events.enumerated() {
            for other in events.dropFirst(index + 1) {
                #expect(
                    areDistinct(feedback.haptic(for: one), feedback.haptic(for: other)), "\(one), \(other)")
            }
        }
    }

    /// Catches a strength that makes two buttons feel the same while both are on screen.
    @Test(arguments: KeyboardOptions.HapticStrength.allCases)
    func whatIsOnScreenTogetherFeelsDifferent(strength: KeyboardOptions.HapticStrength) {
        let feedback = KeyboardFeedback(strength: strength)
        for events in [Self.keys + [.recordingStart, .undo], [.recordingDone, .cancel]] {
            for (index, one) in events.enumerated() {
                for other in events.dropFirst(index + 1) {
                    #expect(
                        areDistinct(feedback.haptic(for: one), feedback.haptic(for: other)),
                        "\(one), \(other)")
                }
            }
        }
    }

    /// Catches a step of a held key that feels like another one, or like the key that was just pressed.
    @Test(arguments: KeyboardOptions.HapticStrength.allCases)
    func theStepsOfAHeldKeyFeelDifferent(strength: KeyboardOptions.HapticStrength) {
        let feedback = KeyboardFeedback(strength: strength)
        let events: [Event] = [
            .letter, .functionKey, .menuOpened, .menuItem, .menuChosen, .menuCancelled,
        ]
        #expect(Set(events.map { feedback.haptic(for: $0)?.generator }).count == events.count)
    }

    /// Catches a generator that is still asleep when its moment comes, so that the feedback is late. The one for
    /// Undo was never woken.
    @Test(
        arguments: [
            (nil, .letter), (nil, .functionKey), (nil, .delete), (nil, .recordingStart),
            (.letter, .letter), (.letter, .delete), (.delete, .deleteRepeat), (.delete, .threshold),
            (.deleteRepeat, .deleteRepeat), (.functionKey, .threshold), (.threshold, .cursorStep),
            (.cursorStep, .cursorStep), (.recordingStart, .threshold), (.recordingStart, .cancel),
            (.recordingStart, .failed), (.threshold, .recordingDone), (.recordingDone, .inserted),
            (.inserted, .undo), (.undo, .failed), (.letter, .menuOpened), (.functionKey, .menuOpened),
            (.menuOpened, .menuItem), (.menuOpened, .menuChosen), (.menuItem, .menuItem),
            (.menuItem, .menuChosen), (.menuItem, .menuCancelled), (.menuChosen, .letter),
            (.functionKey, .menuItem), (.functionKey, .clipInserted), (.clipInserted, .clipInserted),
            (.clipInserted, .delete), (.clipsErased, .functionKey),
        ] as [(Event?, Event)])
    func whatComesNextIsAwake(event: Event?, next: Event) throws {
        let feedback = KeyboardFeedback()
        let generator = try #require(feedback.haptic(for: next)?.generator)
        #expect(feedback.generatorsToPrepare(after: event).contains(generator))
    }
}
