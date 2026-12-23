import EzraInference
import SwiftUI

struct ModelsView: View {
    let library: ModelLibrary
    let settings: AppSettings
    @State private var toDelete: ModelCatalog.Model?

    var body: some View {
        NavigationStack {
            List {
                if let notice = library.crashNotice { crashBanner(notice) }
                Section {
                    ForEach(library.catalog.models, id: \.id) { model in
                        ModelRow(library: library, settings: settings, model: model) { toDelete = model }
                    }
                } footer: {
                    Text(
                        "Each file is checked against a known SHA-256 fingerprint before it is used. Models come from Hugging Face. The internet is used for nothing else."
                    )
                }
                Section {
                    LabeledContent(
                        "Storage used", value: library.footprint.formatted(.byteCount(style: .file)))
                }
            }
            .navigationTitle("Models")
            .confirmationDialog(
                "Delete this model?",
                isPresented: .init(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                titleVisibility: .visible, presenting: toDelete
            ) { model in
                Button("Delete \(library.name(of: model.id))", role: .destructive) { library.delete(model) }
            } message: { _ in
                Text("You can download it again later.")
            }
        }
    }

    private func crashBanner(_ notice: ModelLibrary.CrashNotice) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label(
                    "\(library.name(of: notice.modelID)) may need too much memory", systemImage: "memorychip"
                )
                .font(.headline)
                Text("The app closed while it prepared this model, so it was not tried again.")
                if let id = notice.replacementID {
                    Text("Now using \(library.name(of: id)) instead.")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("crash-banner")
            if let id = notice.suggestionID, let model = library.catalog.model(id: id) {
                Button("Download \(library.name(of: id)) instead") { library.download(model) }
                    .disabled(library.downloads[id] != nil)
            }
            Button("Try \(library.name(of: notice.modelID)) again") { library.retryAfterCrash() }
            if notice.replacementID != nil {
                Button("Keep the smaller model") { library.dismissCrashNotice() }
            }
        }
        .listRowBackground(Color.orange.opacity(0.15))
    }
}

private struct ModelRow: View {
    let library: ModelLibrary
    let settings: AppSettings
    let model: ModelCatalog.Model
    let delete: () -> Void

    private var state: ModelStorage.State { library.states[model.id] ?? .notInstalled }
    private var isActive: Bool { settings.activeModelID == model.id }
    private var isSupported: Bool { library.device.supports(model) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                AdaptiveRow {
                    Text(model.name).font(.headline)
                    if model.id == library.recommended?.id { badge("Recommended", .accentColor) }
                    if isActive { badge("In use", .green) }
                }
                Text("\(languages), \(model.downloadSize.formatted(.byteCount(style: .file)))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            status
            if isSupported || state != .notInstalled {
                AdaptiveRow { actions }.buttonStyle(.bordered).font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("model-\(model.id)")
    }

    private var languages: String {
        model.languages == .english ? String(localized: "English") : String(localized: "Many languages")
    }

    private func badge(_ title: LocalizedStringKey, _ color: Color) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: .capsule)
    }

    @ViewBuilder private var status: some View {
        if let progress = library.downloads[model.id] {
            ProgressView(value: progress.fraction) {
                Text(progress.isVerifying ? "Checking files" : "Downloading")
            } currentValueLabel: {
                Text(
                    "\(progress.completedBytes.formatted(.byteCount(style: .file))) of \(progress.totalBytes.formatted(.byteCount(style: .file)))"
                ).monospacedDigit()
            }
            .font(.footnote)
        } else {
            switch state {
            case .installed(let date):
                note(
                    "Verified with SHA-256 on \(date.formatted(date: .abbreviated, time: .omitted))",
                    "checkmark.shield", .green)
            case .damaged: note("Files are missing or out of date.", "exclamationmark.triangle", .orange)
            case .partial(let bytes):
                note(
                    "Paused. \(bytes.formatted(.byteCount(style: .file))) saved.", "pause.circle", .secondary)
            case .notInstalled:
                if !isSupported {
                    note(
                        "Needs an iPhone with \(model.minimumMemory) GB of memory.", "iphone.slash",
                        .secondary)
                }
            }
            if isSupported, library.downloads[model.id] == nil, library.downloadErrors[model.id] == nil,
                let shortfall = library.shortfalls[model.id]
            {
                note(
                    "Not enough storage. Free up \(shortfall.formatted(.byteCount(style: .file))) first.",
                    "externaldrive.badge.exclamationmark", .orange)
            }
            if let error = library.downloadErrors[model.id] { note(Text(error), "xmark.octagon", .red) }
            if isActive {
                switch library.engineState {
                case .preparing: note("Preparing. Keep the app open.", "gearshape.2", .secondary)
                case .failed(_, let message): note(Text(message), "xmark.octagon", .red)
                case .idle, .ready: EmptyView()
                }
            }
        }
    }

    private func note(_ text: LocalizedStringKey, _ symbol: String, _ color: Color) -> some View {
        note(Text(text), symbol, color)
    }

    private func note(_ text: Text, _ symbol: String, _ color: Color) -> some View {
        Label {
            text
        } icon: {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
        }
        .font(.footnote)
    }

    @ViewBuilder private var actions: some View {
        if library.downloads[model.id] != nil {
            Button("Pause") { library.pauseDownload(model) }
        } else {
            switch state {
            case .notInstalled:
                Button("Download", systemImage: "arrow.down.circle") { library.download(model) }
            case .partial:
                Button("Resume", systemImage: "arrow.down.circle") { library.download(model) }
                deleteButton
            case .damaged:
                Button("Repair", systemImage: "wrench.adjustable") { library.download(model) }
                deleteButton
            case .installed:
                if !isActive {
                    Button("Use", systemImage: "checkmark.circle") { library.select(model) }
                } else if case .failed = library.engineState {
                    // Also covers files that changed without a change in size, which only loading notices.
                    Button("Repair", systemImage: "wrench.adjustable") { library.download(model) }
                }
                deleteButton
            }
        }
    }

    private var deleteButton: some View {
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}
