import EzraFormatting
import Foundation
import Testing

@Suite final class GlossaryStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(
        path: "glossary-\(UUID().uuidString)")
    private var file: URL { folder.appending(path: "glossary.json") }
    private var store: GlossaryStore { GlossaryStore(url: file) }
    private let entry = Glossary.Entry(spoken: "whisper kit", replacement: "WhisperKit")

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func startsEmptyAndKeepsWhatIsSaved() throws {
        #expect(try store.load().isEmpty)
        let glossary = try store.save([entry])
        #expect(glossary.apply(to: "Use whisper kit") == "Use WhisperKit")
        #expect(try store.load() == [entry])
    }

    @Test func aListThatDoesNotWorkIsNotSaved() throws {
        try store.save([entry])
        #expect(throws: Glossary.ValidationError.duplicate(spoken: "Whisper-Kit")) {
            try store.save([entry, .init(spoken: "Whisper-Kit", replacement: "x")])
        }
        #expect(try store.load() == [entry])
    }

    @Test func aFileFromANewerVersionIsAnErrorAndNotAnEmptyList() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"v": 2, "words": []}"#.utf8).write(to: file)
        #expect(throws: GlossaryStore.ReadError.unknownVersion(2)) { try store.load() }
    }

    @Test func aDamagedFileIsAnError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: file)
        #expect(throws: DecodingError.self) { try store.load() }
    }
}
