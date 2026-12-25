import Foundation

/// A moment and a UUID. It names a generation of the clipboard history or of what was learned, and every copy.
///
/// Stamps have an order, and that is a safeguard: a process with old news may touch only what is older than its
/// news, and never what another process has just made.
public struct Stamp: Codable, Hashable, Comparable, Sendable {
    /// Since 1970.
    let milliseconds: Int64
    let id: UUID

    init(_ time: Date, id: UUID = UUID()) {
        // Rounded down, so that nothing lives longer than promised.
        milliseconds = Int64((time.timeIntervalSince1970 * 1000).rounded(.down))
        self.id = id
    }

    /// Later than `previous`, also when the clock was set back in between.
    init(after previous: Stamp?, now: Date) {
        let stamp = Stamp(now)
        milliseconds = max(stamp.milliseconds, previous.map { $0.milliseconds + 1 } ?? .min)
        id = stamp.id
    }

    /// Nil for a name that this type did not write.
    init?(name: some StringProtocol) {
        guard let dash = name.firstIndex(of: "-"), let milliseconds = Int64(name[..<dash]),
            let id = UUID(uuidString: String(name[name.index(after: dash)...]))
        else { return nil }
        self.milliseconds = milliseconds
        self.id = id
        guard self.name == name else { return nil }
    }

    public var name: String { "\(milliseconds)-\(id.uuidString)" }
    var time: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    public static func < (left: Stamp, right: Stamp) -> Bool {
        (left.milliseconds, left.id) < (right.milliseconds, right.id)
    }
}
