import Foundation

/// Where a language model does its calculations.
public enum ComputeUnit: String, Sendable, CaseIterable {
    case processor = "CPU"
    /// The graphics chip. iOS refuses it to an app in the background.
    case metal = "Metal"
}

/// Rewrites text with a language model on this phone. The app knows only this protocol, so tests can replace the
/// engine.
///
/// Call the steps in this order. Loading and preparing are apart, so that a test can measure the memory of each.
/// Cancelling the calling task stops `complete` before the next word. While the engine reads the prompt, which can
/// take seconds, nothing stops it.
public protocol LanguageModelEngine: Sendable {
    /// Starts the engine itself, once for the process. This can take many seconds the first time after an install or
    /// an iOS update, so a test calls it apart from `load`, which does it otherwise. Nothing stops it.
    func start() async
    /// Loads one model file. A model that was loaded before is unloaded first.
    func load(_ file: URL, on unit: ComputeUnit) async throws
    /// Makes the engine's buffers.
    func prepare(threads: Int) async throws
    func complete(_ prompt: LanguageModelPrompt) async throws -> Completion
    func unload() async
}

public struct Completion: Equatable, Sendable {
    public var text: String
    /// The model had more to say, and was stopped.
    public var isCutOff: Bool
    public var promptTokens: Int
    public var generatedTokens: Int
    /// From the start until the first token is there. This is the time for reading the prompt.
    public var timeToFirstToken: Duration
    public var totalTime: Duration

    public init(
        text: String, isCutOff: Bool, promptTokens: Int, generatedTokens: Int, timeToFirstToken: Duration,
        totalTime: Duration
    ) {
        self.text = text
        self.isCutOff = isCutOff
        self.promptTokens = promptTokens
        self.generatedTokens = generatedTokens
        self.timeToFirstToken = timeToFirstToken
        self.totalTime = totalTime
    }
}

public enum LanguageModelError: Error, Equatable {
    /// The Simulator has no engine.
    case noEngine
    case noMetal
    /// The file is damaged, or the engine does not know this kind of model.
    case cannotLoad
    case cannotPrepare
    /// `complete` came before `load` and `prepare`.
    case notPrepared
    case textTooLong
    /// The engine's own number for what went wrong.
    case failed(code: Int)
}
