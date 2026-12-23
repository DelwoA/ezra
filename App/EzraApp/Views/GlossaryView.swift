import EzraFormatting
import SwiftUI

struct GlossaryView: View {
    /// The entry being edited. `index` is nil for a new one.
    private struct Draft: Identifiable {
        let id = UUID()
        var index: Int?
        var spoken = ""
        var replacement = ""
    }

    let library: GlossaryLibrary
    @State private var draft: Draft?
    @State private var deleteError: String?

    var body: some View {
        List {
            Section {
                ForEach(Array(library.entries.enumerated()), id: \.element.spoken) { index, entry in
                    Button {
                        draft = Draft(index: index, spoken: entry.spoken, replacement: entry.replacement)
                    } label: {
                        AdaptiveRow {
                            Text(entry.spoken).foregroundStyle(EzraTheme.muted)
                            Image(systemName: "arrow.right").font(.footnote).foregroundStyle(EzraTheme.accent)
                            Text(entry.replacement).fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .foregroundStyle(EzraTheme.text)
                    .accessibilityLabel("\(entry.spoken) becomes \(entry.replacement)")
                    .accessibilityHint("Opens the entry to change it")
                }
                .onDelete { offsets in
                    do { try library.delete(at: offsets) } catch { deleteError = Self.message(for: error) }
                }
            } footer: {
                Text(
                    "Fixes names and terms after transcription. Whole words only, and capitals do not matter. The list stays on this iPhone."
                )
                .themedFooter()
            }
            .themedRows()
        }
        .endsAboveTabBar()
        .themedPage()
        .overlay {
            if library.isUnreadable {
                ContentUnavailableView(
                    "The glossary cannot be read", systemImage: "exclamationmark.triangle",
                    description: Text("It may come from a newer version of the app. Nothing was changed."))
            } else if library.entries.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No entries yet")
                    } icon: {
                        Image(systemName: "text.book.closed").foregroundStyle(EzraTheme.accent)
                    }
                } description: {
                    Text("For example, \"whisper kit\" can become \"WhisperKit\".")
                } actions: {
                    Button("Add entry", systemImage: "plus") { draft = Draft() }.buttonStyle(.accent)
                }
            }
        }
        .navigationTitle("Glossary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Add", systemImage: "plus") { draft = Draft() }
                .disabled(library.isUnreadable)
                .accessibilityIdentifier("glossary-add")
        }
        .sheet(item: $draft) { draft in
            EntryEditor(spoken: draft.spoken, replacement: draft.replacement) { spoken, replacement in
                try library.save(.init(spoken: spoken, replacement: replacement), at: draft.index)
            }
        }
        .alert("Not deleted", isPresented: .constant(deleteError != nil)) {
            Button("OK") { deleteError = nil }
        } message: {
            Text(deleteError ?? "")
        }
    }

    fileprivate static func message(for error: any Error) -> String {
        switch error {
        case Glossary.ValidationError.emptySpoken:
            String(localized: "Enter what the transcription writes.")
        case Glossary.ValidationError.emptyReplacement:
            String(localized: "Enter what it should be.")
        case Glossary.ValidationError.duplicate(let spoken):
            String(localized: "There is already an entry for \"\(spoken)\".")
        default: error.localizedDescription
        }
    }
}

private struct EntryEditor: View {
    @State var spoken: String
    @State var replacement: String
    let save: (String, String) throws -> Void
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("When the transcription writes", text: $spoken)
                        .accessibilityIdentifier("glossary-spoken")
                    TextField("Replace it with", text: $replacement)
                        .accessibilityIdentifier("glossary-replacement")
                } footer: {
                    if let problem {
                        Text(problem).foregroundStyle(EzraTheme.destructive).accessibilityIdentifier(
                            "glossary-problem")
                    }
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .themedRows()
            }
            .themedPage()
            .navigationTitle("Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try save(
                                spoken.trimmingCharacters(in: .whitespaces),
                                replacement.trimmingCharacters(in: .whitespaces))
                            dismiss()
                        } catch {
                            problem = GlossaryView.message(for: error)
                        }
                    }
                    .accessibilityIdentifier("glossary-save")
                }
            }
        }
    }
}
