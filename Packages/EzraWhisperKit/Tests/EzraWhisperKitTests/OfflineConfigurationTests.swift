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

    private func fields(_ options: DecodingOptions) throws -> [String: String] {
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(options))
        return try #require(object as? [String: Any]).mapValues { "\($0)" }
    }

    /// Catches a setting for drafts that slips into the final text, which would cost accuracy without any error.
    @Test func theFinalTextGetsEverythingWhisperKitDoes() {
        let options = DecodingOptions.dictation(language: "en")
        #expect(options.withoutTimestamps == false)
        #expect(options.temperatureFallbackCount == 5)
        #expect(options.sampleLength == 224)
        #expect(options.wordTimestamps == false)
        #expect(options.promptTokens == nil)
    }

    /// Catches a draft that hears something else than the final text, and one that takes as long.
    @Test func aDraftDiffersInThreeSettings() throws {
        let final = try fields(.dictation(language: "de"))
        let draft = try fields(.draft(language: "de", audio: .milliseconds(5_500)))
        let different = Set(final.keys).union(draft.keys).filter { final[$0] != draft[$0] }
        #expect(different == ["withoutTimestamps", "temperatureFallbackCount", "sampleLength"])
        let options = DecodingOptions.draft(language: "de", audio: .milliseconds(5_500))
        #expect(options.withoutTimestamps == true)
        #expect(options.temperatureFallbackCount == 0)
        #expect(options.sampleLength == 54)
        #expect(
            DecodingOptions.draft(language: "de", audio: .seconds(28)).sampleLength == 224,
            "never more than WhisperKit has room for")
    }
}
