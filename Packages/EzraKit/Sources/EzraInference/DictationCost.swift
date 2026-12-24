import EzraFormatting
import Foundation
import Synchronization

/// What one dictation cost the iPhone, for the live words test. It has no field for anything that was said.
///
/// iOS ends an app that works too much behind another one. Nothing in the app can tell what happened then, except for
/// a file that was written before.
public struct DictationCost: Codable, Equatable, Sendable {
    public enum Step: String, Codable, Sendable {
        case recording
        case transcribing
        /// It has its text, failed or was cancelled.
        case over
    }

    struct Load: Codable, Equatable, Sendable {
        /// The time of all threads together.
        var processor: Duration
        var window: Duration

        /// 1 is one core that never rests. It can be more.
        var share: Double { processor / window }
    }

    /// iOS looks at the last 60 seconds, and ended an app that had worked for 48 of them.
    static let window = Duration.seconds(60)

    /// Version and build number.
    public let app: String
    public let startedAt: Date
    public internal(set) var step = Step.recording
    public internal(set) var recorded = Duration.zero
    /// Between two pieces of sound, or from the last one until now.
    var longestGap: Duration?
    /// The highest one over 60 seconds. The one since the start until the dictation is that old.
    var load: Load?
    var memory: UInt64?
    /// Since the app started, which includes loading the model.
    var highestMemory: UInt64?

    init(app: String, startedAt: Date) {
        self.app = app
        self.startedAt = startedAt
    }

    /// Nil if there is none, or if another build wrote something else.
    public init?(contentsOf file: URL) {
        guard let data = try? Data(contentsOf: file),
            let cost = try? JSONDecoder().decode(Self.self, from: data)
        else { return nil }
        self = cost
    }
}

/// Adds up the numbers of a running dictation. It has no clock, so that tests need no waiting. Every time counts from
/// the start of the dictation.
struct CostMeter: Sendable {
    private(set) var cost: DictationCost
    private var lastPieceAt: Duration?
    private var readings: [(time: Duration, processor: Duration)] = []

    init(_ cost: DictationCost) { self.cost = cost }

    mutating func heard(recorded: Duration, at time: Duration) {
        measureGap(at: time)
        lastPieceAt = time
        cost.recorded = recorded
    }

    mutating func recordingEnded(at time: Duration) {
        measureGap(at: time)
        lastPieceAt = nil
        cost.step = .transcribing
    }

    mutating func end() { cost.step = .over }

    /// - Parameter processor: what the process has used since it started.
    mutating func read(processor: Duration, memory: UInt64?, highestMemory: UInt64?, at time: Duration) {
        // Sound that has stopped for good shows up only here.
        measureGap(at: time)
        cost.memory = memory
        cost.highestMemory = highestMemory
        readings.append((time, processor))
        while readings.count > 1, time - readings[1].time >= DictationCost.window { readings.removeFirst() }
        guard let first = readings.first, time > first.time else { return }
        let load = DictationCost.Load(processor: processor - first.processor, window: time - first.time)
        // Ten busy seconds say nothing about a minute, so only whole ones are compared.
        if let highest = cost.load, highest.window >= DictationCost.window, load.share <= highest.share {
            return
        }
        cost.load = load
    }

    private mutating func measureGap(at time: Duration) {
        guard let lastPieceAt else { return }
        cost.longestGap = max(cost.longestGap ?? .zero, time - lastPieceAt)
    }
}

/// Measures one dictation, and writes the numbers to a file once a second.
public final class DictationCostRecorder: Sendable {
    private let clock = ContinuousClock()
    private let start: ContinuousClock.Instant
    private let file: URL
    private let meter: Mutex<CostMeter>
    private let writing = Mutex(())
    private let timer = Mutex<Task<Void, Never>?>(nil)

    /// Replaces the numbers of the dictation before.
    ///
    /// - Parameter app: version and build number.
    public init(app: String, file: URL) {
        start = clock.now
        self.file = file
        meter = Mutex(CostMeter(DictationCost(app: app, startedAt: .now)))
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        timer.withLock {
            $0 = Task(priority: .utility) { [weak self] in
                while !Task.isCancelled, let self {
                    writeDown()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    /// Call for each piece of sound, where it is recorded.
    public func heard(recorded: Duration) {
        let time = clock.now - start
        meter.withLock { $0.heard(recorded: recorded, at: time) }
    }

    /// The text is still to come.
    public func recordingEnded() {
        let time = clock.now - start
        meter.withLock { $0.recordingEnded(at: time) }
    }

    /// Call however the dictation ended. A second call does no harm.
    @discardableResult
    public func finish() -> DictationCost {
        timer.withLock { $0?.cancel() }
        meter.withLock { $0.end() }
        return writeDown()
    }

    @discardableResult
    private func writeDown() -> DictationCost {
        // One after another, so that the timer cannot put older numbers over the last ones.
        writing.withLock { _ in
            let time = clock.now - start
            let cost = meter.withLock {
                $0.read(
                    processor: Self.processorTime, memory: ProcessMemory.current.used,
                    highestMemory: ProcessMemory.highest, at: time)
                return $0.cost
            }
            try? JSONEncoder().encode(cost).write(to: file, options: .atomic)
            return cost
        }
    }

    /// Of all threads since the process started, also of those that have ended.
    private static var processorTime: Duration {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return .zero }
        return [usage.ru_utime, usage.ru_stime].reduce(.zero) {
            $0 + .seconds($1.tv_sec) + .microseconds(Int($1.tv_usec))
        }
    }
}

extension DictationCost {
    /// What the live words test shows for each dictation.
    var lines: [String] {
        let processor = load.map {
            "\(Int(($0.share * 100).rounded())) % of one core over \(Int(($0.window / .seconds(1)).rounded())) s"
        }
        return [
            "Processor: highest \(processor ?? "not measured")",
            "Longest gap in the sound: \(longestGap?.inHundredths ?? "not measured")",
        ]
    }

    /// The whole result, for a dictation of an earlier start of the app.
    public var text: String {
        let end =
            switch step {
            case .recording: "The app ended while it recorded"
            case .transcribing: "The app ended while it made the text"
            case .over: "It was over before the app ended"
            }
        let head = [
            "App \(app)",
            "Started: \(startedAt.formatted(.iso8601))",
            "Recorded \(recorded.inTenths). \(end)",
        ]
        let tail =
            "Memory: \(memory.map(ProcessMemory.megabytes) ?? "unknown") used, "
            + "highest since the app started \(highestMemory.map(ProcessMemory.megabytes) ?? "unknown")"
        return (head + lines + [tail]).joined(separator: "\n")
    }
}
