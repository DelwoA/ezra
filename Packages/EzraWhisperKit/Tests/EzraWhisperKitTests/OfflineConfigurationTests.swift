import EzraInference
import Foundation
import Testing
import WhisperKit

@testable import EzraWhisperKit

@Suite struct OfflineConfigurationTests {
    @Test func usesLocalFilesAndStaysQuiet() {
        let model = InstalledModel(
            id: "test", modelFolder: URL(filePath: "/models/test"),
            tokenizerFolder: URL(filePath: "/tokenizers/test"))
        let config = WhisperKitConfig.offline(for: model)
        #expect(config.download == false)
        #expect(config.modelFolder == "/models/test")
        #expect(config.tokenizerFolder == model.tokenizerFolder)
        #expect(config.verbose == false, "verbose logging would write transcripts to the system log")
        #expect(config.logLevel == .none)
        #expect(config.prewarm == true)
    }
}
