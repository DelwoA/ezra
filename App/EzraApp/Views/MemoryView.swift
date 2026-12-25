import EzraFormatting
import EzraIPC
import EzraMemory
import SwiftUI

/// What the keyboard has learned from the user, and the way to change it, switch it off and erase it.
struct MemoryView: View {
    let services: AppServices
    @State private var editing: MemoryEditing
    @State private var taught = ""
    @State private var problem: String?
    @FocusState private var isTrying: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var library: MemoryLibrary { services.memory }
    private var name: String { services.identity.displayName }

    init(services: AppServices) {
        self.services = services
        _editing = State(initialValue: MemoryEditing(services.memory))
    }

    /// When to read the files again.
    private struct Visit: Equatable {
        let isActive: Bool
        let generation: Stamp?
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(
                            "What \(name) knows about how you write. It never leaves this iPhone. Tap anything underlined to change it."
                        )
                        .font(.subheadline)
                        .foregroundStyle(EzraTheme.muted)
                        .padding(.horizontal, 4)
                        content
                        MemorySwitches(services: services, editing: editing)
                    }
                    .padding(16)
                }
                // As on the home page: the keyboard comes, grows or gives way to another one, or the phone turns.
                .onScrollGeometryChange(for: EdgeInsets.self, of: \.contentInsets) { _, _ in
                    showOffers(scroller)
                }
                // The keyboard is there already if the user comes from the field above.
                .onChange(of: isTrying) { showOffers(scroller) }
            }
            // So nobody scrolls the offered words away while typing.
            .scrollDismissesKeyboard(.immediately)
            // The keyboard covers the tab bar, and needs the room.
            .endsAboveTabBar(!isTrying)
            // In landscape, the title would leave no room for the offered words.
            .toolbarVisibility(
                isTrying && verticalSizeClass == .compact ? .hidden : .automatic, for: .navigationBar
            )
            .showsMessage(of: editing)
            .background(EzraTheme.page)
            .navigationTitle("Memory")
            .toolbar {
                Button("Add", systemImage: "plus") { editing.openNew() }
                    .disabled(library.state != .open)
                    .accessibilityIdentifier("memory-add")
            }
        }
        .sheet(item: $editing.draft) { MemoryEntryView($0, editing: editing) }
        .onDisappear { editing.endMessage() }
        .task(id: Visit(isActive: scenePhase == .active, generation: library.options?.generation)) {
            if scenePhase == .active { await library.refresh() }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification)
        ) { _ in
            Task { await library.refresh() }
        }
    }

    /// The offered words stand above the field. iOS keeps only the field in view, and the words behind the title.
    private func showOffers(_ scroller: ScrollViewProxy) {
        guard isTrying else { return }
        withAnimation { scroller.scrollTo("try", anchor: .bottom) }
    }

    @ViewBuilder private var content: some View {
        switch library.state {
        case .unread: EmptyView()
        case .open:
            if let question = library.items.questions.first { ask(about: question) }
            summary
            MemoryTryIt(library: library, isFocused: $isTrying)
                // Not quite down to the keyboard. This takes no room on the page.
                .padding(.bottom, 8).id("try").padding(.bottom, -8)
            MemoryProgressCard(progress: .init(offeredByThousand: library.memory?.offeredByThousand ?? []))
        case .closed:
            state(
                "What was learned cannot be read right now. iOS opens it when this iPhone is unlocked.",
                "lock", .neutral)
        case .newerVersion:
            state(
                "A newer version of \(name) has written this, and nothing was changed. Until you update the app, the keyboard offers and learns no words of yours. To start again instead, erase everything below.",
                "arrow.down.app", .neutral)
        case .damaged:
            state(
                "Your own words cannot be read, and nothing was written over them. Until you erase everything below, the keyboard offers and learns no words of yours.",
                "exclamationmark.triangle", .warning)
        case .unreachable:
            state(
                "This build is not signed, so the keyboard cannot reach the app.",
                "exclamationmark.triangle", .neutral)
        }
    }

    private func state(_ text: LocalizedStringKey, _ symbol: String, _ tone: Tone) -> some View {
        Note(text, symbol, tone).card().accessibilityIdentifier("memory-state")
    }

    // MARK: The question

    private func ask(about item: MemoryItem) -> some View {
        let others = library.items.questions.count - 1
        return VStack(alignment: .leading, spacing: 4) {
            Text("Is \"\(item.text)\" right?")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("memory-question")
            Group {
                Text("Heard \(item.spoken) times in dictations, never typed.")
                if others > 0 { Text("\(others) more after this.") }
            }
            .font(.footnote)
            .foregroundStyle(EzraTheme.secondary)
            AdaptiveRow {
                Button("It is right") { withAnimation { editing.confirm(item) } }
                    .accessibilityIdentifier("memory-right")
                Button("Fix it") { editing.open(item) }.accessibilityIdentifier("memory-fix")
                Button("Forget") { withAnimation { editing.forget(item) } }
                    .accessibilityIdentifier("memory-wrong")
            }
            .buttonStyle(.quiet)
            .padding(.top, 6)
        }
        .card(.accent)
        .accessibilityElement(children: .contain)
    }

    // MARK: The summary

    private var summary: some View {
        let summary = MemorySummary(
            library.items,
            words: (library.memory?.typedWords ?? 0) + (library.memory?.spokenWords ?? 0),
            unknown: library.memory?.unknownWords ?? 0)
        return VStack(alignment: .leading, spacing: 14) {
            if summary.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing learned yet").font(.headline).accessibilityIdentifier("memory-empty")
                    Text(
                        library.options?.isOn == true
                            ? "Type or dictate a little, or add your own words."
                            : "Learning is off. You can still add your own words for later."
                    )
                    .font(.subheadline).foregroundStyle(EzraTheme.secondary)
                }
            } else {
                MemorySentences(summary: summary, open: editing.open)
                if summary.count == 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No words of your own yet").font(.headline)
                        Text(
                            "This page names what is not ordinary English. To change or forget any other word, open \"See all\" and search for it."
                        )
                        .font(.subheadline).foregroundStyle(EzraTheme.secondary)
                    }
                }
            }
            teach
            if !summary.isEmpty {
                NavigationLink {
                    MemoryListView(editing: editing)
                } label: {
                    HStack {
                        Text(summary.seeAll())
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(EzraTheme.accent)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("memory-see-all")
            }
        }
        .card()
    }

    private var teach: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("Teach it a word or phrase", text: $taught)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("memory-teach")
                Button("Save", action: save)
                    .buttonStyle(.accent)
                    .disabled(!taught.contains { !$0.isWhitespace })
                    .accessibilityIdentifier("memory-teach-save")
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .background(EzraTheme.well, in: .rect(cornerRadius: 14))
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(EzraTheme.destructive)
                    .accessibilityIdentifier("memory-teach-problem")
            }
        }
        .onChange(of: taught) { problem = nil }
    }

    private func save() {
        do {
            try editing.add(taught)
            taught = ""
        } catch {
            let words = MemoryEditing.words(for: error)
            problem = words
            AccessibilityNotification.Announcement(words).post()
        }
    }
}

/// Switches learning on and off, erases, and says what is never learned.
private struct MemorySwitches: View {
    let services: AppServices
    let editing: MemoryEditing
    @State private var asksToTurnOff = false
    @State private var asksToErase = false
    /// Only until the user leaves the page or the app, because the next word may be learned then.
    @State private var hasErased = false
    @Environment(\.scenePhase) private var scenePhase

    private var library: MemoryLibrary { services.memory }
    private var name: String { services.identity.displayName }

    var body: some View {
        if let options = library.options {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Learn from me", isOn: learns)
                    .accessibilityIdentifier("memory-on")
                    .confirmationDialog(
                        "Keep what was learned?", isPresented: $asksToTurnOff, titleVisibility: .visible
                    ) {
                        Button("Turn off and keep") { carryOut { library.change(isOn: false) } }
                        Button("Turn off and erase", role: .destructive) { erase(isOn: false) }
                    } message: {
                        Text(
                            "Kept words stay on this iPhone, and the keyboard does not use them until you turn this on again. Erasing also removes the words that you have added."
                        )
                    }
                if options.isOn {
                    Divider().overlay(EzraTheme.hairline)
                    Toggle(
                        "From what I type",
                        isOn: choice(options.fromTyping) { library.change(fromTyping: $0) }
                    )
                    .accessibilityIdentifier("memory-from-typing")
                    if services.setup.keyboard.fullAccess == .off {
                        Note(
                            "Without Full Access the keyboard learns nothing from what you type. It still offers what was learned. A typed word that you forget is no longer offered, but it stays in a file on this iPhone until you erase everything.",
                            "info.circle", .neutral)
                    }
                    Divider().overlay(EzraTheme.hairline)
                    Toggle(
                        "From what I dictate",
                        isOn: choice(options.fromDictation) { library.change(fromDictation: $0) }
                    )
                    .accessibilityIdentifier("memory-from-dictation")
                } else {
                    Note("The keyboard learns nothing, and uses nothing of this.", "pause.circle", .neutral)
                }
            }
            .frame(minHeight: 44)
            .card()
            .onChange(of: scenePhase) { hasErased = false }
            .onDisappear { hasErased = false }
            VStack(alignment: .leading, spacing: 8) {
                Button("Erase everything learned", role: .destructive) { asksToErase = true }
                    .buttonStyle(.quiet)
                    .accessibilityIdentifier("memory-erase")
                    .confirmationDialog(
                        "Erase everything that was learned?", isPresented: $asksToErase,
                        titleVisibility: .visible
                    ) {
                        Button("Erase", role: .destructive) { erase() }
                    } message: {
                        Text(
                            "This also erases the words that you have added or changed. Entries in the glossary stay. You cannot take it back."
                        )
                    }
                if library.isUnfinished {
                    Note(Text(unfinished), "exclamationmark.triangle", .warning)
                    Button("Try again") {
                        carryOut { services.publishStatusAndErase() }
                        Task { await library.refresh() }
                    }
                    .buttonStyle(.quiet)
                    .accessibilityIdentifier("memory-retry")
                } else if hasErased {
                    Note("Erased", "checkmark", .success).accessibilityIdentifier("memory-erased")
                }
            }
            .card()
        }
        Text(
            "Only on this iPhone, not in backups, and never sent. No message is kept as a whole. Nothing is learned in fields that say they are for a password, a code or a card, but some password fields do not say so. If a password was learned, search for it under \"See all\" and forget it there."
        )
        .font(.footnote)
        .foregroundStyle(EzraTheme.muted)
        .padding(.horizontal, 4)
    }

    private var unfinished: LocalizedStringResource {
        "\(name) could not finish this. What was learned may still be there, or the keyboard does not know your choice yet. The app tries again each time you open it."
    }

    /// Switching off asks what to do with the words. While it asks, the switch stays where the finger has put it.
    private var learns: Binding<Bool> {
        .init(
            get: { library.options?.isOn == true && !asksToTurnOff },
            set: { isOn in
                if isOn { carryOut { library.change(isOn: true) } } else { asksToTurnOff = true }
            })
    }

    private func choice(_ isOn: Bool, change: @escaping (Bool) -> Void) -> Binding<Bool> {
        .init(get: { isOn }, set: { isOn in carryOut { change(isOn) } })
    }

    private func carryOut(_ step: () -> Void) {
        hasErased = false
        withAnimation { step() }
        if library.isUnfinished { announce(unfinished) }
    }

    /// Says so only when it is true.
    private func erase(isOn: Bool? = nil) {
        var isDone = false
        carryOut {
            // There is nothing left that Undo could bring back.
            editing.endMessage()
            isDone = library.erase(isOn: isOn, now: .now)
        }
        guard isDone else { return }
        withAnimation { hasErased = true }
        announce("Erased")
    }

    private func announce(_ text: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: text)).post()
    }
}
