import EzraFormatting
import EzraMemory
import SwiftUI

/// Everything that was learned, with a search that also finds ordinary words.
struct MemoryListView: View {
    let editing: MemoryEditing
    @State private var query = ""
    /// Nil until the search has ended for the first time.
    @State private var groups: [MemoryGroup]?

    private struct Search: Equatable {
        let query: String
        let items: [MemoryItem]
    }

    var body: some View {
        List {
            ForEach(groups ?? []) { group in
                Section {
                    ForEach(group.items) { item in row(item, most: group.mostUses) }
                } header: {
                    HStack {
                        title(of: group.kind)
                        Spacer()
                        Text(group.items.count, format: .number)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                .themedRows()
            }
        }
        .endsAboveTabBar()
        .themedPage()
        .overlay { if groups?.isEmpty == true, editing.library.state == .open { nothing } }
        .showsMessage(of: editing)
        .navigationTitle("Everything learned")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .toolbar {
            Button("Add", systemImage: "plus") { editing.openNew() }
                .disabled(editing.library.state != .open)
                .accessibilityIdentifier("memory-list-add")
        }
        .task(id: Search(query: query, items: editing.library.items)) {
            let found = await MemoryGroup.groups(of: editing.library.items, matching: query)
            guard !Task.isCancelled else { return }
            withAnimation(groups == nil ? nil : .default) { groups = found }
        }
    }

    private func title(of kind: MemoryItem.Kind) -> Text {
        switch kind {
        case .word: Text("Words")
        case .phrase: Text("Phrases")
        case .next: Text("What comes next")
        case .emoji: Text("Emoji")
        }
    }

    private func row(_ item: MemoryItem, most: Int) -> some View {
        Button {
            editing.open(item)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.text(of: item))
                    Text(item.origin()).font(.footnote).foregroundStyle(EzraTheme.muted)
                }
                Spacer(minLength: 0)
                if item.isPinned {
                    Image(systemName: "pin.fill").font(.footnote).foregroundStyle(EzraTheme.muted)
                        .accessibilityLabel("Always offered first")
                }
                bar(for: item, most: most)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(EzraTheme.text)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens it, to change or forget it")
        .accessibilityIdentifier("memory-row-\(item.text)")
        .swipeActions {
            // Not a destructive role: the row would then go before the file is written.
            Button("Forget") { editing.forget(item) }.tint(EzraTheme.destructive)
        }
    }

    /// How often it is used, beside the others of its section.
    private func bar(for item: MemoryItem, most: Int) -> some View {
        Capsule()
            .fill(EzraTheme.accent)
            .frame(
                width: 58 * max(0.08, CGFloat(item.typed + item.spoken) / CGFloat(max(1, most))), height: 4
            )
            .frame(width: 58, alignment: .trailing)
            .accessibilityHidden(true)
    }

    /// What the user types is grey, and what the keyboard then offers has the colour of the app.
    private static func text(of item: MemoryItem) -> AttributedString {
        guard let halves = item.halves else { return AttributedString(item.text) }
        var typed = AttributedString(halves.typed + " ")
        typed.swiftUI.foregroundColor = EzraTheme.muted
        var offered = AttributedString(halves.offered)
        if item.emoji == nil { offered.swiftUI.foregroundColor = EzraTheme.accent }
        return typed + offered
    }

    private var nothing: some View {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasOthers = wanted.isEmpty && !editing.library.items.isEmpty
        return ContentUnavailableView {
            Label {
                if hasOthers {
                    Text("No words of your own yet")
                } else {
                    wanted.isEmpty ? Text("Nothing learned yet") : Text("Nothing found")
                }
            } icon: {
                Image(systemName: "bookmark").foregroundStyle(EzraTheme.accent)
            }
        } description: {
            if hasOthers {
                Text("The search also finds ordinary words, and what you have used only a few times.")
            }
        } actions: {
            Button {
                editing.openNew(wanted)
            } label: {
                wanted.isEmpty ? Text("Add a word or phrase") : Text("Add \"\(wanted)\"")
            }
            .buttonStyle(.accent)
            .accessibilityIdentifier("memory-add-found")
        }
    }
}

/// One section of the list.
private struct MemoryGroup: Identifiable, Sendable {
    let kind: MemoryItem.Kind
    let items: [MemoryItem]
    let mostUses: Int
    var id: MemoryItem.Kind { kind }

    /// There can be thousands of ordinary words to look through.
    @concurrent nonisolated static func groups(
        of items: [MemoryItem], matching query: String
    ) async -> [MemoryGroup] {
        let isSearch = query.contains { !$0.isWhitespace }
        let found = isSearch ? items.search(query) : items.filter(\.isShown).bestFirst
        return MemoryItem.Kind.allCases.compactMap { kind in
            let items = found.filter { $0.kind == kind }
            guard !items.isEmpty else { return nil }
            return MemoryGroup(
                kind: kind, items: items, mostUses: items.map { $0.typed + $0.spoken }.max() ?? 0)
        }
    }
}
