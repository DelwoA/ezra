import EzraDictation
import EzraFormatting
import EzraInference
import Observation
import UIKit

/// The live words test in Customize: what the last dictations measured, with live words and without them.
///
/// The list is kept in memory only. The cost of the last dictation is also in a file, because iOS may end the app in the
/// middle of it, and then that file is all there is to look at.
@Observable
final class LiveWordsTest {
    private(set) var report = DraftReport(
        device: Hardware.identifier,
        system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)", app: AppVersion.full)

    /// The last dictation before the app was started this time. Nil if there was none.
    let beforeThisStart: DictationCost?
    @ObservationIgnored private let file: URL

    init(file: URL) {
        self.file = file
        beforeThisStart = DictationCost(contentsOf: file)
    }

    func add(_ entry: DraftReport.Entry) { report.add(entry) }

    /// A dictation starts. Call `finish` on what this returns, however it ends.
    func measureCost() -> DictationCostRecorder { DictationCostRecorder(app: AppVersion.full, file: file) }
}
