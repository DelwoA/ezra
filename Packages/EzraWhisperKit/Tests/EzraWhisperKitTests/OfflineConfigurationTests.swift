import EzraInference
import Foundation
import Testing
import WhisperKit

@testable import EzraWhisperKit

@Suite struct OfflineConfigurationTests {
    @Test func usesLocalFilesAndStaysQuiet() throws {
        let model = InstalledModel(
            model: try #require(ModelCatalog.bundled().models.first), folder: URL(filePath: "/models/test"))
        let config = WhisperKitConfig.offline(for: model)
        #expect(config.download == false)
        #expect(config.modelFolder == "/models/test/weights")
        #expect(config.tokenizerFolder?.path == "/models/test/tokenizer")
        #expect(config.verbose == false, "verbose logging would write transcripts to the system log")
        #expect(config.logLevel == .none)
        #expect(config.prewarm == true)
    }

    @Test func decodesQuietlyInTheChosenLanguage() {
        let options = DecodingOptions.dictation(language: "de")
        #expect(options.verbose == false)
        #expect(options.language == "de")
        #expect(options.detectLanguage == false)
        #expect(options.skipSpecialTokens == true)
    }
}
