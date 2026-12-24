import EzraFormatting
import Foundation

/// What the language model test found: memory, speed, heat, and what the model made of the fixed sentences.
///
/// The text is English on every phone, because the person who runs the test sends it to the people who build the app.
/// Its only free text is what the model wrote about the fixed sentences.
public struct LanguageModelTestReport: Equatable, Sendable {
    /// What does not change during the test.
    public struct Setup: Equatable, Sendable {
        /// Tells this result apart from an older one that is still on the page.
        public var startedAt: Date
        /// Such as "iPhone13,2".
        public var device: String
        /// Such as "iOS 26.2".
        public var system: String
        /// Version and build number.
        public var app: String
        public var engine: String
        public var processorFeatures: [String]
        /// Nil if no speech model is loaded. The test then shows less memory than real use.
        public var speechModelID: String?
        public var isMicrophoneOn: Bool
        public var memoryAtAppStart: ProcessMemory

        public init(
            startedAt: Date, device: String, system: String, app: String, engine: String,
            processorFeatures: [String], speechModelID: String?, isMicrophoneOn: Bool,
            memoryAtAppStart: ProcessMemory
        ) {
            self.startedAt = startedAt
            self.device = device
            self.system = system
            self.app = app
            self.engine = engine
            self.processorFeatures = processorFeatures
            self.speechModelID = speechModelID
            self.isMicrophoneOn = isMicrophoneOn
            self.memoryAtAppStart = memoryAtAppStart
        }
    }

    public struct Answer: Equatable, Sendable {
        public let sentence: FixedSentence
        public let completion: Completion

        public init(sentence: FixedSentence, completion: Completion) {
            self.sentence = sentence
            self.completion = completion
        }

        public var passed: Bool { !completion.isCutOff && sentence.accepts(completion.text) }
    }

    public enum Outcome: Equatable, Sendable {
        case finished
        case stopped
        /// Error names and numbers, and nothing that a system wrote for people to read.
        case failed(String)

        public static func failed(_ error: any Error) -> Outcome {
            switch error {
            case LanguageModelError.failed(let code): .failed("engine code \(code)")
            case let error as LanguageModelError: .failed("\(error)")
            case ModelLoadError.notEnoughMemory(let needed, let available):
                .failed("not enough free memory: \(needed) bytes needed, \(available) left")
            default: .failed("\((error as NSError).domain) \((error as NSError).code)")
            }
        }

        fileprivate var text: String {
            switch self {
            case .finished: "finished"
            case .stopped: "stopped before the end"
            case .failed(let reason): "failed (\(reason))"
            }
        }
    }

    /// All sentences on one unit, with a model that was loaded for it.
    public struct Run: Equatable, Sendable {
        public var unit: ComputeUnit
        public var threads: Int
        public var outcome = Outcome.finished
        /// Close to nothing if the engine was running already. No other time includes it.
        public var engineStartTime: Duration?
        public var loadTime: Duration?
        public var prepareTime: Duration?
        /// With the engine running, and without a model.
        public var memoryBeforeLoading: ProcessMemory?
        public var memoryWithModel: ProcessMemory?
        public var memoryWhenPrepared: ProcessMemory?
        /// The most that was in use at any moment after the engine had started.
        public var peakMemory: UInt64?
        public var memoryAfterUnload: ProcessMemory?
        /// Of the whole app, all threads added together.
        public var processorTime: Duration?
        /// Everything together, with loading.
        public var totalTime: Duration?
        public var answers: [Answer] = []

        public init(unit: ComputeUnit, threads: Int) {
            self.unit = unit
            self.threads = threads
        }

        public var passed: Int { answers.count(where: \.passed) }
    }

    /// Why the test ended.
    public enum End: String, Sendable {
        /// Also what the page shows if iOS ends the app during the test.
        case unfinished = "on screen; the test did not get to its end"
        case done = "on screen the whole time"
        case userStopped = "on screen; the test was stopped by hand"
        case leftScreen = "left the screen, which stopped the test"
        case dictationStarted = "on screen; a dictation stopped the test"
        case speechModelLoading = "on screen; a speech model that had to load stopped the test"
    }

    public var setup: Setup
    public var modelID: String
    /// The first 8 characters.
    public var modelHash: String
    public var end = End.unfinished
    public var memoryBefore: ProcessMemory
    public var heatBefore: ProcessInfo.ThermalState
    public var heatAfter: ProcessInfo.ThermalState?
    public var runs: [Run] = []

    public init(
        setup: Setup, model: LanguageModel, memoryBefore: ProcessMemory, heatBefore: ProcessInfo.ThermalState
    ) {
        self.setup = setup
        modelID = model.id
        modelHash = String(model.sha256.prefix(8))
        self.memoryBefore = memoryBefore
        self.heatBefore = heatBefore
    }

    // MARK: Text

    public var text: String {
        let features =
            setup.processorFeatures.isEmpty ? "none" : setup.processorFeatures.joined(separator: ", ")
        let head = """
            Language model test
            Started: \(setup.startedAt.formatted(.iso8601))
            \(setup.device), \(setup.system), app \(setup.app)
            Model: \(modelID), \(modelHash)
            Engine: llama.cpp \(setup.engine), processor features: \(features)
            Speech model: \(setup.speechModelID.map { "\($0), loaded" } ?? "not loaded")
            Microphone: \(setup.isMicrophoneOn ? "on" : "off")
            App: \(end.rawValue)
            Heat: \(heatBefore.name) before, \(heatAfter?.name ?? "not measured") after
            Memory at app start: \(setup.memoryAtAppStart.text)
            Memory before the test: \(memoryBefore.text)
            """
        return ([head] + runs.map(\.text)).joined(separator: "\n\n")
    }
}

extension LanguageModelTestReport.Run {
    fileprivate var text: String {
        let completions = answers.map(\.completion)
        let promptTokens = completions.reduce(0) { $0 + $1.promptTokens }
        let promptTime = completions.reduce(.zero) { $0 + $1.timeToFirstToken }
        let generatedTokens = completions.reduce(0) { $0 + $1.generatedTokens }
        let generationTime = completions.reduce(.zero) { $0 + $1.totalTime - $1.timeToFirstToken }
        let head = """
            \(unit.rawValue), \(threads) threads: \(outcome.text), \(passed) of \(answers.count) passed
            Engine start: \(Self.milliseconds(engineStartTime))
            Loading: \(Self.milliseconds(loadTime)), preparing: \(Self.milliseconds(prepareTime))
            Prompt: \(promptTokens) tokens, \(Self.rate(promptTokens, promptTime))
            Generated: \(generatedTokens) tokens, \(Self.rate(generatedTokens, generationTime))
            Whole run: \(Self.milliseconds(totalTime)), processor time: \(Self.milliseconds(processorTime))
            Memory before loading: \(memoryBeforeLoading?.text ?? "not measured")
            Memory with the model: \(memoryWithModel?.text ?? "not measured")
            Memory when prepared: \(memoryWhenPrepared?.text ?? "not measured")
            Highest memory: \(peakMemory.map(ProcessMemory.megabytes) ?? "not measured")
            Memory after unloading: \(memoryAfterUnload?.text ?? "not measured")
            """
        return ([head] + answers.map(\.text)).joined(separator: "\n")
    }

    private static func milliseconds(_ time: Duration?) -> String {
        time.map(\.inMilliseconds) ?? "not measured"
    }

    private static func rate(_ tokens: Int, _ time: Duration) -> String {
        time > .zero
            ? String(format: "%.1f per second", Double(tokens) / (time / .seconds(1))) : "not measured"
    }
}

extension LanguageModelTestReport.Answer {
    fileprivate var text: String {
        let first = completion.timeToFirstToken.inMilliseconds
        let total = completion.totalTime.inMilliseconds
        let tokens = "\(completion.promptTokens) + \(completion.generatedTokens) tokens"
        // One line for each sentence, whatever the model wrote.
        let answer = completion.text.split(whereSeparator: \.isNewline).joined(separator: " / ")
        return """
            \(sentence.number). \(passed ? "pass" : "FAIL")\(completion.isCutOff ? ", cut off" : ""), \(tokens), \
            first after \(first), all after \(total): \(answer)
            """
    }
}

extension Duration {
    fileprivate var inMilliseconds: String { String(format: "%.0f ms", self / .milliseconds(1)) }
}

extension ProcessInfo.ThermalState {
    fileprivate var name: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}
