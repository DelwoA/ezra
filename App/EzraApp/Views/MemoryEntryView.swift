import EzraFormatting
import EzraMemory
import SwiftUI

/// The sheet for one entry, or for a new one.
struct MemoryEntryView: View {
    let editing: MemoryEditing
    let item: MemoryItem?
    @State private var text: String
    @State private var isPinned: Bool
    @State private var isInDictations = true
    @State private var problem: String?
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(_ draft: MemoryEditing.Draft, editing: MemoryEditing) {
        self.editing = editing
        item = draft.item
        _text = State(initialValue: draft.text)
        _isPinned = State(initialValue: draft.item?.isPinned ?? false)
    }

    /// Only where the app has written the word itself, and the user has just corrected it.
    private var asksAboutDictations: Bool {
        guard let item, item.spoken > 0, item.kind != .emoji, editing.library.canCorrectDictations else {
            return false
        }
        let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !new.isEmpty && new != item.text
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Word or phrase", text: $text)
                            .focused($isFocused)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .accessibilityIdentifier("memory-text")
                        if let emoji = item?.emoji { Text(emoji) }
                    }
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(EzraTheme.destructive)
                            .accessibilityIdentifier("memory-problem")
                    } else {
                        Text(item?.history() ?? newEntry).themedFooter()
                            .accessibilityIdentifier("memory-history")
                    }
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .themedRows()

                Section {
                    Toggle("Always offer it first", isOn: $isPinned)
                        .accessibilityIdentifier("memory-pin")
                    if asksAboutDictations {
                        Toggle(isOn: $isInDictations) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Write it like this in dictations")
                                Text("Adds it to the glossary.")
                                    .font(.footnote).foregroundStyle(EzraTheme.muted)
                            }
                        }
                        .accessibilityIdentifier("memory-in-dictations")
                    }
                }
                .themedRows()

                if let item {
                    Section {
                        Button("Forget", role: .destructive) {
                            editing.forget(item)
                            dismiss()
                        }
                        .foregroundStyle(EzraTheme.destructive)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("memory-forget")
                    }
                    .themedRows()
                }
            }
            .themedPage()
            .navigationTitle(item == nil ? "Add" : "Change")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).accessibilityIdentifier("memory-save")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = item == nil }
    }

    private var newEntry: String {
        String(localized: "The keyboard offers it as soon as you have saved it.")
    }

    private func save() {
        do {
            if let item {
                try editing.save(
                    item, as: text, isPinned: isPinned, inDictations: asksAboutDictations && isInDictations)
            } else {
                try editing.add(text, isPinned: isPinned)
            }
            dismiss()
        } catch {
            let words = MemoryEditing.words(for: error)
            problem = words
            AccessibilityNotification.Announcement(words).post()
        }
    }
}
