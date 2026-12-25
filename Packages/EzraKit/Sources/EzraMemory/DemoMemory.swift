import EzraFormatting
import EzraIPC
import Foundation
import Observation

/// Made-up entries for screenshots and UI tests, in a folder of their own. Nothing here ever meets what the user wrote, and
/// the keyboard does not see it.
extension MemoryLibrary {
    /// - Parameter directory: emptied first, so that each start begins with the same entries.
    public static func demo(in directory: URL, vocabulary: Vocabulary) throws -> MemoryLibrary {
        try? FileManager.default.removeItem(at: directory)
        let host = MemoryHost(directory: directory)
        let library = MemoryLibrary(host: host, vocabulary: vocabulary)
        let settings = DemoSettings()
        library.connection = Connection(
            saved: { settings.options }, published: { nil }, save: { settings.options = $0 },
            publish: { true }, glossary: { settings.glossary }, saveGlossary: { settings.glossary = $0 })
        library.visit(published: nil, now: .now, publish: { true })
        guard let options = library.options else { return library }
        _ = try KeyboardMemoryStore(directory: directory).write(
            typed: Data(DemoFiles.typed.utf8), replacing: nil, in: options.generation)
        _ = try host.write(
            spoken: Data(DemoFiles.spoken.utf8), after: options, save: { settings.options = $0 },
            publish: { true })
        return library
    }
}

/// In place of the app's settings and its glossary.
@MainActor @Observable private final class DemoSettings {
    var options: MemoryOptions?
    var glossary: [Glossary.Entry] = []
}

private enum DemoFiles {
    static let typed = """
        memory 1 1f 8420
        n 2010 380 410 450 470 500 530 550 570 210
        e ✅ check 6 8
        e 🎉 congrats 9 8
        e 👍 ela 8 7
        g can we move the call 8 8
        g good morning team 15 8
        g let me know 14 8
        g on my way now 9 8
        g talk to you tomorrow 4 7
        p ela machan 23 8
        p let me 31 8
        p oya kohomada 16 8
        w call 44 8
        w can 90 8
        w check 21 8
        w congrats 9 8
        w ela 31 8
        w gedara 15 7
        w good 60 8
        w hari 37 8
        w know 52 8
        w kohomada 41 8
        w let 48 8
        w machan 58 8
        w me 140 8
        w morning 33 8
        w move 18 8
        w my 160 8
        w nethmi 48 8 Nethmi !
        w now 71 8
        w on 180 8
        w oya 35 8
        w oyata 27 8
        w ruwan 21 8 Ruwan
        w talk 20 8
        w team 36 8
        w the 610 8
        w to 420 8
        w tomorrow 29 8
        w way 24 8
        w we 130 8
        w you 380 8

        """

    static let spoken = """
        memory 1 2e 2350
        n 96 0 0 0
        g can we move the call 8 2
        g good morning team 6 2
        g let me know 5 2
        g talk to you tomorrow 3 1
        w call 12 2
        w can 20 2
        w carsun 4 2 Carsun
        w good 14 2
        w hari 2 1
        w know 11 2
        w let 10 2
        w me 25 2
        w morning 9 2
        w move 10 2
        w nethmi 16 2 Nethmi
        w netmi 3 1 Netmi
        w ruwan 12 2 Ruwan
        w talk 6 2
        w team 9 2
        w the 170 2
        w to 110 2
        w tomorrow 8 2
        w we 31 2
        w you 77 2

        """
}
