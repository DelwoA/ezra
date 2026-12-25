import Foundation
import Synchronization

/// What the keyboard remembers about loading its speech model, in its own defaults.
///
/// iOS ends a keyboard that needs too much memory, and no error handler runs. If the model is the reason, it must not end the
/// keyboard each time it opens. In the first minute after an installation, Core ML also prepares the model for the chip.
///
/// A model is named by a mark, with everything in it that makes a new preparation necessary.
public final class ModelRecord: Sendable {
    private enum Key {
        static let prepared = "preparedModel"
        static let tried = "triedModel"
        /// How often in a row a try with that one has begun and not ended well.
        static let tries = "modelTries"
    }

    /// After so many, only a tap of the user starts another one.
    static let triesByItself = 2

    /// Nil for the keyboard's own defaults.
    private let suite: String?
    private let isTrying = Mutex(false)
    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public init(suite: String? = nil) { self.suite = suite }

    public func isPrepared(_ mark: String) -> Bool { defaults.string(forKey: Key.prepared) == mark }
    public func setPrepared(_ mark: String) { defaults.set(mark, forKey: Key.prepared) }

    /// Whether the keyboard may load this one without being asked.
    public func mayTryByItself(_ mark: String) -> Bool { tries(of: mark) < Self.triesByItself }

    private func tries(of mark: String) -> Int {
        defaults.string(forKey: Key.tried) == mark ? defaults.integer(forKey: Key.tries) : 0
    }

    /// - Parameter work: prepares or loads the model.
    public func attempt<Result>(_ mark: String, _ work: () throws -> Result) rethrows -> Result {
        isTrying.withLock { $0 = true }
        defer { isTrying.withLock { $0 = false } }
        let tries = tries(of: mark) + 1
        defaults.set(mark, forKey: Key.tried)
        defaults.set(tries, forKey: Key.tries)
        let result = try work()
        forgetTries()
        return result
    }

    /// Call when the keyboard leaves the screen. If iOS ends it there in the middle of a try, that says nothing about the model.
    /// A keyboard that tries nothing knows nothing new, so it leaves the count of the others as it is.
    public func leave() {
        if isTrying.withLock({ $0 }) { forgetTries() }
    }

    private func forgetTries() { defaults.removeObject(forKey: Key.tries) }
}
