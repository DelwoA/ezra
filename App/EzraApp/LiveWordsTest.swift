import EzraFormatting
import EzraInference
import Observation
import UIKit

/// The live words test in Customize: what the last dictations measured, with live words and without them.
///
/// It is kept in memory only, so nothing about a dictation is saved.
@Observable
final class LiveWordsTest {
    private(set) var report = DraftReport(
        device: Hardware.identifier,
        system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", app: AppVersion.full)

    func add(_ entry: DraftReport.Entry) { report.add(entry) }
}
