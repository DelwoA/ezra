/// The pages of the first launch, in order.
public enum SetupPage: String, CaseIterable, Sendable {
    case welcome
    case model
    case microphone
    case keyboard
    case tryIt
    case done

    /// The ones with a tick to earn.
    public static let steps: [SetupPage] = [.model, .microphone, .keyboard, .tryIt]
}

/// Which page comes next. The page is saved, and what is ticked on it is not: that is `SetupFacts`.
public struct SetupFlow: Equatable, Sendable {
    private static let finished = "finished"

    /// Nil once the user is through. The app then shows its home page.
    public private(set) var page: SetupPage?
    public private(set) var isGoingBack = false
    /// Nobody has used the app before. False for somebody who has updated it, in the middle of the introduction or after
    /// it, or who set it up before there was one.
    public let isFirstLaunch: Bool
    /// Someone who is set up looks at the introduction again.
    public private(set) var isSecondLook = false

    /// - Parameter saved: what `saved` was when the app last ran, or nil on the first launch with this flow.
    public init(saved: String?, facts: SetupFacts) {
        switch saved {
        case nil: page = facts.wasSetUpBefore ? nil : .welcome
        case Self.finished: page = nil
        // Another version of the app may have saved a page that this one does not have.
        case let saved?: page = SetupPage(rawValue: saved) ?? Self.next(after: .welcome, facts)
        }
        isFirstLaunch = saved == nil && page != nil
        settle(facts)
    }

    /// Call when the user comes back. The keyboard may be gone, and then there is nothing left to try.
    public mutating func settle(_ facts: SetupFacts) {
        if page == .tryIt, !facts.keyboard.isAdded { page = .keyboard }
    }

    /// A second look is not saved: the next start of the app shows the home page.
    public var saved: String { isSecondLook ? Self.finished : page?.rawValue ?? Self.finished }

    public mutating func goOn(_ facts: SetupFacts) {
        guard let page else { return }
        isGoingBack = false
        self.page = Self.next(after: page, facts, showsDoneSteps: isSecondLook)
    }

    /// From the first page through every step, also the ones that are done.
    public mutating func startAgain() {
        page = .welcome
        isGoingBack = false
        isSecondLook = true
    }

    /// The user asked for something else meanwhile. A first launch goes on.
    public mutating func endSecondLook() {
        if isSecondLook { page = nil }
    }

    public mutating func goBack() {
        guard let page, let index = SetupPage.steps.firstIndex(of: page) else { return }
        isGoingBack = true
        self.page = index == 0 ? .welcome : SetupPage.steps[index - 1]
    }

    /// The keyboard asked for a page that solves a problem. Without effect once the user is through.
    public mutating func open(_ page: SetupPage) {
        guard self.page != nil else { return }
        isGoingBack = false
        self.page = page
    }

    /// Leaves out what needs no attention. The user may have done it earlier, or outside the app.
    private static func next(
        after page: SetupPage, _ facts: SetupFacts, showsDoneSteps: Bool = false
    ) -> SetupPage? {
        SetupPage.allCases.drop { $0 != page }.dropFirst().first { page in
            switch page {
            case .welcome, .done: true
            case .model: showsDoneSteps || facts.model != .ready
            case .microphone: showsDoneSteps || facts.microphone != .allowed
            case .keyboard: showsDoneSteps || !facts.keyboard.isAdded
            // Without the keyboard there is nothing to try.
            case .tryIt: facts.keyboard.isAdded
            }
        }
    }

    /// How long the page stays before the flow goes on by itself: long enough to see the tick. Nil if it waits
    /// for the user, as it always does after Back. On a second look every step has its tick already, and the user
    /// came to read.
    public func pause(_ facts: SetupFacts, hasDictated: Bool) -> Duration? {
        guard !isGoingBack else { return nil }
        switch page {
        case .model: return facts.model == .downloading && !isSecondLook ? .seconds(1.3) : nil
        case .microphone: return facts.microphone == .allowed && !isSecondLook ? .seconds(1.5) : nil
        case .tryIt: return hasDictated ? .seconds(1.5) : nil
        case .done: return facts.gap == nil ? .seconds(3.6) : nil
        case .welcome, .keyboard, nil: return nil
        }
    }
}
