import EzraFormatting
import EzraInference
import Observation
import UIKit

/// The live words test in Customize: a switch, and what the last dictations measured.
///
/// Both are kept in memory only, so each start of the app begins without drafts, and nothing about a dictation is
/// saved.
@Observable
final class LiveWordsTest {
    /// Read at the start of a dictation.
    var draftsWhileSpeaking = false
    private(set) var report = DraftReport(
        device: Hardware.identifier,
        system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", app: AppVersion.full)

    func add(_ entry: DraftReport.Entry) { report.add(entry) }
}
