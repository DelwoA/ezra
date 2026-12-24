import EzraFormatting
import Foundation

/// What the live words test measured in the last dictations, with and without drafts.
///
/// The text is English on every phone, because the person who runs the test sends it to the people who build the app.
/// It has no field for anything that was said.
public struct DraftReport: Equatable, Sendable {
    /// One dictation.
    public struct Entry: Equatable, Sendable {
        /// Nil for a made-up engine.
        public var modelID: String?
        public var recorded: Duration
        /// Nil if the switch was off.
        public var drafts: DraftSummary?
        /// Nil if the dictation ended without a text.
        public var textAfterTick: Duration?
        public var heatBefore: ProcessInfo.ThermalState
        public var heatAfter: ProcessInfo.ThermalState
        public var isLowPowerMode: Bool
        /// After the dictation.
        public var memory: ProcessMemory
        /// Since the app started, which includes loading the model.
        public var highestMemory: UInt64?

        public init(
            modelID: String?, recorded: Duration, drafts: DraftSummary?, textAfterTick: Duration?,
            heatBefore: ProcessInfo.ThermalState, heatAfter: ProcessInfo.ThermalState, isLowPowerMode: Bool,
            memory: ProcessMemory, highestMemory: UInt64?
        ) {
            self.modelID = modelID
            self.recorded = recorded
            self.drafts = drafts
            self.textAfterTick = textAfterTick
            self.heatBefore = heatBefore
            self.heatAfter = heatAfter
            self.isLowPowerMode = isLowPowerMode
            self.memory = memory
            self.highestMemory = highestMemory
        }
    }

    /// Older ones are dropped.
    static let limit = 10

    /// Such as "iPhone13,2".
    public let device: String
    /// Such as "iOS 27.3".
    public let system: String
    /// Version and build number.
    public let app: String
    public private(set) var entries: [Entry] = []
    private var dropped = 0

    public init(device: String, system: String, app: String) {
        self.device = device
        self.system = system
        self.app = app
    }

    public mutating func add(_ entry: Entry) {
        entries.append(entry)
        if entries.count > Self.limit {
            entries.removeFirst()
            dropped += 1
        }
    }

    public var text: String {
        let head = """
            Live words test
            \(device), \(system), app \(app)
            Times are medians. The number of drafts is in brackets.
            """
        let texts = entries.enumerated().map { "\(dropped + $0.offset + 1). \($0.element.text)" }
        return ([head] + texts).joined(separator: "\n\n")
    }
}

extension DraftReport.Entry {
    fileprivate var text: String {
        let head = """
            Drafts \(drafts == nil ? "off" : "on"), \(modelID ?? "no model"). Recorded \(recorded.inTenths)
            """
        let tail = [
            "Text after the tick: \(textAfterTick?.inTenths ?? "none")",
            "Heat: \(heatBefore.name) before, \(heatAfter.name) after. Low Power Mode: \(isLowPowerMode ? "on" : "off")",
            "Memory: \(memory.used.map(ProcessMemory.megabytes) ?? "unknown") used, "
                + "highest since the app started \(highestMemory.map(ProcessMemory.megabytes) ?? "unknown")",
        ]
        return ([head] + (drafts?.lines ?? []) + tail).joined(separator: "\n   ")
    }
}

extension DraftSummary {
    /// The gate for live words is about drafts of up to this much audio.
    private static let short = Duration.seconds(14)
    private static let lengths: [(name: String, range: Range<Duration>)] = [
        ("Audio up to 3 s", .zero..<(.seconds(3))),
        ("3 to 7 s", .seconds(3)..<(.seconds(7))),
        ("7 to 14 s", .seconds(7)..<short),
        ("14 s and more", short..<(.seconds(60))),
    ]

    fileprivate var lines: [String] {
        let behindAnotherApp = drafts.filter { !$0.isInFront }
        let inFront = drafts.filter(\.isInFront)
        // Real use is behind another app, so those drafts count. The others only if there is nothing else.
        let counted = behindAnotherApp.isEmpty ? inFront : behindAnotherApp
        // A draft after a finished chunk had to wait for the model, so it says nothing about the usual delay.
        let usual = counted.filter { !$0.followsChunk }
        var lines = [
            "Drafts: \(drafts.count) (in the app \(inFront.count), behind another app \(behindAnotherApp.count)), "
                + "failed \(failures.count)" + (failures.last.map { ", last with \($0)" } ?? "")
        ]
        if let end { lines.append("No more drafts with this model: \(end.reason)") }
        lines += Self.lengths.compactMap { length in
            Self.line(length.name, usual.filter { length.range.contains($0.audio) })
        }
        let delays = usual.filter { $0.audio < Self.short }.compactMap(\.behind)
        if let median = Self.median(delays), let longest = delays.max() {
            lines.append("Up to 14 s together: \(median.inTenths) behind, longest \(longest.inTenths)")
        }
        lines += [Self.line("First draft after a finished chunk", counted.filter(\.followsChunk))].compactMap(
            \.self)
        if !behindAnotherApp.isEmpty {
            lines += [Self.line("In the app", inFront)].compactMap(\.self)
        }
        lines.append(
            "Stopping a draft: longest \(longestStop?.inHundredths ?? "not measured"), "
                + "at the tick \(stopAtTick?.inHundredths ?? "not measured")")
        return lines
    }

    /// Nil without drafts.
    private static func line(_ name: String, _ drafts: [Draft]) -> String? {
        guard let took = median(drafts.map(\.took)) else { return nil }
        let behind = median(drafts.compactMap(\.behind))
        let words = behind.map { "words \($0.inTenths) behind the voice" } ?? "no new words"
        return "\(name): one draft \(took.inTenths), \(words) (\(drafts.count))"
    }

    static func median(_ times: [Duration]) -> Duration? {
        let sorted = times.sorted()
        guard !sorted.isEmpty else { return nil }
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
}

extension DraftHealth.End {
    fileprivate var reason: String {
        switch self {
        case .slow: "two in a row were slow"
        case .slowToStop: "one was slow to stop"
        case .failing(let error): "two in a row failed or were slow, last with \(error)"
        }
    }
}

extension Duration {
    fileprivate var inTenths: String { String(format: "%.1f s", self / .seconds(1)) }
    fileprivate var inHundredths: String { String(format: "%.2f s", self / .seconds(1)) }
}
