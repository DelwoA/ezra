import EzraInference
import WhisperKit

extension WhisperKitConfig {
    /// The only configuration Ezra may load a model with: local files, no download and no transcript logs.
    ///
    /// This does not stop WhisperKit from downloading a tokenizer that is missing or damaged. The caller
    /// must run `InstalledModel.preflight` first.
    static func offline(for model: InstalledModel) -> WhisperKitConfig {
        WhisperKitConfig(
            modelFolder: model.modelFolder.path,
            tokenizerFolder: model.tokenizerFolder,
            // WhisperKit logs the text it decodes when `verbose` is on, which is its default.
            verbose: false,
            logLevel: .none,
            // Prepares one part of the model at a time, which lowers peak memory.
            prewarm: true,
            load: true,
            download: false)
    }
}
