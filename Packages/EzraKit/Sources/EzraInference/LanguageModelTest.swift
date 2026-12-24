import EzraFormatting
import Foundation
import Synchronization

/// Runs the fixed sentences through a language model, on one unit after the other, and measures each run.
public struct LanguageModelTest: Sendable {
    public enum Event: Equatable, Sendable {
        case running(ComputeUnit, sentence: Int)
        /// After each run, so that a run that ends the app does not take the results before it along.
        case measured(LanguageModelTestReport)
    }

    /// Every iPhone that Ezra is made for has two fast cores. More threads would wait for the slow ones.
    public static let threads = 2

    private let model: LanguageModel
    private let folder: URL
    private let engine: any LanguageModelEngine
    private let loadGuard: ModelLoadGuard

    public init(
        model: LanguageModel, folder: URL, engine: any LanguageModelEngine, loadGuard: ModelLoadGuard
    ) {
        self.model = model
        self.folder = folder
        self.engine = engine
        self.loadGuard = loadGuard
    }

    /// Cancelling the task stops the test, and what was measured until then is returned. The caller knows why, and
    /// sets `end`.
    /// - Throws: if not even the first run could start, for example because too little memory is free.
    /// - Parameter units: Metal belongs last. Once iOS has refused it, the engine needs a new model for anything else.
    public func run(
        setup: LanguageModelTestReport.Setup, on units: [ComputeUnit] = [.processor, .metal],
        onEvent: @Sendable (Event) async -> Void
    ) async throws -> LanguageModelTestReport {
        var report = LanguageModelTestReport(
            setup: setup, model: model, memoryBefore: .current,
            heatBefore: ProcessInfo.processInfo.thermalState)
        for unit in units where !Task.isCancelled {
            do {
                // The marker stays for the whole run, because the memory can also run out after the load.
                let run = try await loadGuard.load(model, in: folder, needing: model.estimatedPeakMemory) {
                    await measure(unit, onEvent: onEvent)
                }
                report.runs.append(run)
            } catch {
                guard !report.runs.isEmpty else { throw error }
                var run = LanguageModelTestReport.Run(unit: unit, threads: Self.threads)
                run.outcome = error is CancellationError ? .stopped : .failed(error)
                report.runs.append(run)
            }
            report.heatAfter = ProcessInfo.processInfo.thermalState
            await onEvent(.measured(report))
        }
        if !Task.isCancelled { report.end = .done }
        return report
    }

    private func measure(
        _ unit: ComputeUnit, onEvent: @Sendable (Event) async -> Void
    ) async -> LanguageModelTestReport.Run {
        var run = LanguageModelTestReport.Run(unit: unit, threads: Self.threads)
        let clock = ContinuousClock()
        // Before everything else is measured, because it happens once and would hide what the model takes.
        run.engineStartTime = await clock.measure { await engine.start() }
        run.memoryBeforeLoading = .current
        let start = clock.now
        let processorTime = Self.processorTime()
        let peak = PeakMemory()
        let watch = Task { await peak.watch() }
        do {
            await onEvent(.running(unit, sentence: 1))
            run.loadTime = try await clock.measure { try await engine.load(model.file(in: folder), on: unit) }
            run.memoryWithModel = .current
            run.prepareTime = try await clock.measure { try await engine.prepare(threads: Self.threads) }
            run.memoryWhenPrepared = .current
            for sentence in FixedSentence.all {
                try Task.checkCancellation()
                await onEvent(.running(unit, sentence: sentence.number))
                let prompt = LanguageModelPrompt.cleanUp(sentence.input, names: FixedSentence.names)
                run.answers.append(
                    .init(sentence: sentence, completion: try await engine.complete(prompt)))
            }
        } catch is CancellationError {
            run.outcome = .stopped
        } catch {
            run.outcome = .failed(error)
        }
        run.processorTime = Self.processorTime() - processorTime
        run.totalTime = clock.now - start
        watch.cancel()
        await watch.value
        run.peakMemory = peak.value
        await engine.unload()
        run.memoryAfterUnload = .current
        return run
    }

    /// What this app has used of the processor since it started, all threads added together.
    private static func processorTime() -> Duration {
        .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)))
    }
}

/// Looks at the memory 20 times a second, because the highest moment is inside a call to the engine.
private final class PeakMemory: Sendable {
    private let highest = Mutex<UInt64?>(nil)

    var value: UInt64? { highest.withLock { $0 } }

    func watch() async {
        repeat {
            if let used = ProcessMemory.current.used {
                highest.withLock { $0 = max($0 ?? 0, used) }
            }
            try? await Task.sleep(for: .milliseconds(50))
        } while !Task.isCancelled
    }
}
