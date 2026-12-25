import AVFAudio
import CoreML
import Foundation
import Testing

@testable import EzraWhisper

/// Uses a real model, so it runs only on request:
///
///     WHISPER_TEST_WEIGHTS=<folder with the weights of an English model> WHISPER_TEST_AUDIO=<speech file, 16 kHz> \
///     WHISPER_TEST_TEXT="<words that must appear>" swift test --package-path Packages/EzraWhisper
@Suite(.enabled(if: ProcessInfo.processInfo.environment["WHISPER_TEST_WEIGHTS"] != nil))
struct RealModelTests {
    @Test func transcribesSpeech() throws {
        let environment = ProcessInfo.processInfo.environment
        let whisper = try Whisper(folder: URL(filePath: try #require(environment["WHISPER_TEST_WEIGHTS"])))
        let file = try AVAudioFile(
            forReading: URL(filePath: try #require(environment["WHISPER_TEST_AUDIO"])),
            commonFormat: .pcmFormatFloat32, interleaved: false)
        #expect(file.processingFormat.sampleRate == 16_000)
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let sound = Array(
            UnsafeBufferPointer(
                start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))

        let text = try whisper.text(of: sound, care: .full)
        #expect(text.text.lowercased().contains(try #require(environment["WHISPER_TEST_TEXT"]).lowercased()))
        #expect(!text.text.contains("<|"), "signs are not text")
        let last = try #require(text.segments.last)
        #expect(last.end > 0 && last.end <= Double(sound.count) / 16_000 + 1)

        // A draft leaves nothing behind that changes the final text.
        let draft = try whisper.text(of: Array(sound.prefix(3 * 16_000)), care: .draft)
        #expect(!draft.text.isEmpty && draft.text.count < text.text.count)
        #expect(try whisper.text(of: sound, care: .full) == text)
        #expect(throws: CancellationError.self) { try whisper.text(of: sound, care: .full) { true } }
    }

    @Test func anotherModelIsRefused() throws {
        #expect(throws: (any Error).self) { try Whisper(folder: URL(filePath: "/nowhere")) }
    }
}
