import EzraFormatting
import EzraMemory
import Observation
import SwiftUI

/// What the user changes on the pages of Memory, and what the pages say about it.
@Observable
final class MemoryEditing {
    /// What the sheet is about.
    struct Draft: Identifiable {
        let id = UUID()
        /// Nil for a new entry.
        var item: MemoryItem?
        var text = ""
    }

    /// Stands for some seconds.
    struct Message: Identifiable, Equatable {
        let id = UUID()
        let text: String
        var canUndo = false
    }

    let library: MemoryLibrary
    var draft: Draft?
    private(set) var message: Message?

    init(_ library: MemoryLibrary) { self.library = library }

    func open(_ item: MemoryItem) { draft = Draft(item: item, text: item.text) }
    func openNew(_ text: String = "") { draft = Draft(text: text) }

    /// Throws `MemoryLibrary.Problem`, for the place where the user has typed the text.
    func add(_ text: String, isPinned: Bool = false) throws {
        try library.add(text, isPinned: isPinned)
        sayWhatChanged()
    }

    func save(_ item: MemoryItem, as text: String, isPinned: Bool, inDictations: Bool) throws {
        try library.save(item, as: text, isPinned: isPinned, inDictations: inDictations)
        sayWhatChanged()
    }

    func confirm(_ item: MemoryItem) { change { try library.confirm(item) } }

    func forget(_ item: MemoryItem) { change { try library.forget(item) } }

    func undo() {
        // The keyboard may have dropped its counts of a forgotten word already.
        let isForgotten = library.lastChange?.isForgotten == true
        do {
            if try !library.undo() {
                say(String(localized: "Taken back, but not in the glossary."))
            } else if isForgotten {
                say(String(localized: "It is back."))
            } else {
                say(String(localized: "It is as it was before."))
            }
        } catch {
            // It can still be taken back.
            say(Self.words(for: error), canUndo: true)
        }
    }

    /// The time is over, or the user has left the page.
    func endMessage() {
        message = nil
        library.endUndo()
    }

    private func change(_ step: () throws -> Void) {
        do {
            try step()
            sayWhatChanged()
        } catch {
            say(Self.words(for: error))
        }
    }

    private func sayWhatChanged() {
        let text =
            switch library.lastChange?.kind {
            case .forgotten: String(localized: "Forgotten")
            case .forgottenInGlossary: String(localized: "Forgotten, also in the glossary")
            case .forgottenWithoutGlossary:
                String(localized: "Forgotten for the keyboard. The glossary still writes it.")
            case .savedWithoutGlossary:
                String(localized: "Saved for the keyboard. The glossary could not take it.")
            case .saved where library.options?.isOn == true:
                String(localized: "Saved. The keyboard knows it now.")
            case .saved, nil: String(localized: "Saved")
            }
        say(text, canUndo: true)
    }

    private func say(_ text: String, canUndo: Bool = false) {
        message = Message(text: text, canUndo: canUndo)
        AccessibilityNotification.Announcement(text).post()
    }

    static func words(for problem: any Error) -> String {
        switch problem as? MemoryLibrary.Problem {
        case .empty: String(localized: "Enter a word or a phrase.")
        case .tooLong: String(localized: "At most six words and 60 characters.")
        case .full:
            String(localized: "There is no room for more of your own words. Forget one of them first.")
        case .isThereAlready(let text): String(localized: "\"\(text)\" is there already.")
        case .notSaved, nil:
            String(localized: "This could not be saved, and nothing has changed. Try again in a moment.")
        }
    }
}

extension View {
    /// The message about the last change, below the title.
    func showsMessage(of editing: MemoryEditing) -> some View {
        overlay(alignment: .top) {
            if let message = editing.message {
                MemoryMessage(message: message, editing: editing).id(message.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: editing.message)
    }
}

private struct MemoryMessage: View {
    let message: MemoryEditing.Message
    let editing: MemoryEditing
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver

    var body: some View {
        HStack(spacing: 4) {
            Text(message.text).padding(.vertical, 12).accessibilityIdentifier("memory-message")
            if message.canUndo {
                Button("Undo") { editing.undo() }
                    .underline()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityIdentifier("memory-undo")
            }
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(EzraTheme.page)
        .padding(.leading, 18)
        .padding(.trailing, message.canUndo ? 6 : 18)
        .background(EzraTheme.text, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        // Moves nothing, so it needs no other form for Reduce Motion.
        .transition(.opacity)
        .task {
            // Whoever listens needs longer to get to the button.
            let time: Duration = !message.canUndo ? .seconds(3) : hasVoiceOver ? .seconds(20) : .seconds(8)
            guard (try? await Task.sleep(for: time)) != nil else { return }
            editing.endMessage()
        }
    }
}
