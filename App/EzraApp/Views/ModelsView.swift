import EzraInference
import SwiftUI

struct ModelsView: View {
    let library: ModelLibrary
    let settings: AppSettings
    @State private var toDelete: ModelCatalog.Model?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    storage
                    if let notice = library.crashNotice { CrashBanner(library: library, notice: notice) }
                    ForEach(library.catalog.models, id: \.id) { model in
                        ModelCard(library: library, settings: settings, model: model) { toDelete = model }
                    }
                    Text("Speed and accuracy compare these models with each other.")
                        .font(.footnote)
                        .foregroundStyle(EzraTheme.muted)
                        .padding(.horizontal, 4)
                }
                .padding(16)
            }
            .endsAboveTabBar()
            .background(EzraTheme.page)
            .navigationTitle("Models")
            .confirmationDialog(
                "Delete this model?",
                isPresented: .init(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                titleVisibility: .visible, presenting: toDelete
            ) { model in
                Button("Delete \(library.name(of: model.id))", role: .destructive) { library.delete(model) }
            } message: { _ in
                Text("You can download it again at any time.")
            }
        }
    }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveRow {
                Text("On-device storage").font(.headline)
                Spacer(minLength: 8)
                Text(library.footprint, format: .byteCount(style: .file, spellsOutZero: false))
                    .font(.subheadline.weight(.medium)).monospacedDigit()
            }
            Label {
                Text(
                    "Each file comes from Hugging Face and is checked against a known SHA-256 fingerprint. After the download, everything works offline."
                )
            } icon: {
                Image(systemName: "checkmark.shield").foregroundStyle(EzraTheme.accent)
                    .accessibilityHidden(true)
            }
            .font(.footnote)
            .foregroundStyle(EzraTheme.muted)
        }
        .card()
    }
}

/// A model ended the app while it loaded.
private struct CrashBanner: View {
    let library: ModelLibrary
    let notice: ModelLibrary.CrashNotice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text("\(library.name(of: notice.modelID)) may need too much memory")
                } icon: {
                    Image(systemName: "memorychip").foregroundStyle(Tone.warning.color)
                }
                .font(.headline)
                Text("The app closed while it prepared this model, so it was not tried again.")
                if let id = notice.replacementID {
                    Text("Now using \(library.name(of: id)) instead.")
                }
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("crash-banner")
            AdaptiveRow {
                if let id = notice.suggestionID, let model = library.catalog.model(id: id) {
                    Button("Download \(library.name(of: id))") { library.download(model) }
                        .buttonStyle(.accent)
                        .disabled(library.downloads[id] != nil)
                }
                Button("Try again") { library.retryAfterCrash() }
                    .buttonStyle(.quiet)
                    .accessibilityLabel("Try \(library.name(of: notice.modelID)) again")
                if notice.replacementID != nil {
                    Button("Keep the smaller model") { library.dismissCrashNotice() }.buttonStyle(.quiet)
                }
            }
        }
        .card(.warning)
    }
}

private struct ModelCard: View {
    let library: ModelLibrary
    let settings: AppSettings
    let model: ModelCatalog.Model
    let delete: () -> Void

    private var state: ModelStorage.State { library.states[model.id] ?? .notInstalled }
    private var isActive: Bool { settings.activeModelID == model.id }
    private var isSupported: Bool { library.device.supports(model) }
    private var isRecommended: Bool { model.id == library.recommended?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                Text(model.name).font(.headline)
                if isRecommended { Badge("Recommended", tone: .accent) }
                if isActive { Badge("In use", tone: .success) }
            }
            facts
            status
            if isSupported || state != .notInstalled {
                AdaptiveRow { actions }
            }
        }
        .card()
        .opacity(isSupported || state != .notInstalled ? 1 : 0.65)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("model-\(model.id)")
    }

    private var facts: some View {
        // Two rows, because five facts never fit beside each other.
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveRow {
                Badge(speed, "bolt")
                Badge(accuracy, "scope")
            }
            AdaptiveRow {
                Badge(Text(model.downloadSize, format: .byteCount(style: .file)))
                Badge(model.languages == .english ? "English" : "Many languages")
                if model.minimumMemory > 0 { Badge("\(model.minimumMemory) GB memory or more") }
            }
        }
    }

    /// Compared with the other models. Nobody has measured them on iPhones yet.
    private var speed: LocalizedStringKey {
        switch model.size {
        case .tiny: "Fastest"
        case .base: "Fast"
        case .small: "Medium speed"
        case .turbo: "Slowest"
        }
    }

    private var accuracy: LocalizedStringKey {
        switch model.size {
        case .tiny: "Basic accuracy"
        case .base: "Fair accuracy"
        case .small: "Good accuracy"
        case .turbo: "Best accuracy"
        }
    }

    // MARK: Status

    @ViewBuilder private var status: some View {
        if let progress = library.downloads[model.id] {
            ProgressView(value: progress.fraction) {
                AdaptiveRow {
                    Text(progress.isVerifying ? "Checking files" : "Downloading")
                    Spacer(minLength: 8)
                    Text(
                        "\(progress.completedBytes.formatted(.byteCount(style: .file))) of \(progress.totalBytes.formatted(.byteCount(style: .file)))"
                    )
                    .monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(EzraTheme.secondary)
            }
            .progressViewStyle(CapsuleProgressStyle())
        } else {
            switch state {
            case .installed(let date):
                note(
                    "Verified on \(date.formatted(date: .abbreviated, time: .omitted))", "checkmark.shield",
                    .success)
            case .damaged:
                note(
                    "Files are missing or out of date. Tap Repair.", "exclamationmark.triangle", .warning)
            case .partial(let bytes):
                note("Paused. \(bytes.formatted(.byteCount(style: .file))) saved.", "pause.circle", .neutral)
            case .notInstalled:
                if !isSupported {
                    note(
                        "Needs an iPhone with \(model.minimumMemory) GB of memory.", "iphone.slash",
                        .neutral)
                }
            }
            if isSupported, library.downloadErrors[model.id] == nil,
                let shortfall = library.shortfalls[model.id]
            {
                note(
                    "Free up \(shortfall.formatted(.byteCount(style: .file))) to download this.",
                    "externaldrive.badge.exclamationmark", .warning)
            }
            if let error = library.downloadErrors[model.id] { note(Text(error), "xmark.octagon", .error) }
            if isActive {
                switch library.engineState {
                case .preparing:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(EzraTheme.accent)
                        Text("Preparing it for this iPhone. Keep the app open.").font(.footnote)
                    }
                case .failed(_, let message): note(Text(message), "xmark.octagon", .error)
                case .idle, .ready: EmptyView()
                }
            }
        }
    }

    private func note(_ text: LocalizedStringKey, _ symbol: String, _ tone: Tone) -> some View {
        note(Text(text), symbol, tone)
    }

    private func note(_ text: Text, _ symbol: String, _ tone: Tone) -> some View {
        Label {
            text
        } icon: {
            Image(systemName: symbol).foregroundStyle(tone.color).accessibilityHidden(true)
        }
        .font(.footnote)
    }

    // MARK: Actions

    @ViewBuilder private var actions: some View {
        if library.downloads[model.id] != nil {
            Button("Pause", systemImage: "pause.fill") { library.pauseDownload(model) }.buttonStyle(.quiet)
            if library.canCancelDownload(model) {
                Button("Cancel", role: .destructive) { library.cancelDownload(model) }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(EzraTheme.destructive)
                    .frame(minWidth: 60, minHeight: 44)
                    .accessibilityHint("Deletes what has been downloaded")
            }
        } else {
            switch state {
            case .notInstalled:
                let download = Button("Download", systemImage: "arrow.down.circle") {
                    library.download(model)
                }
                // One orange button on the page tells a new user where to start.
                if isRecommended, settings.activeModelID == nil {
                    download.buttonStyle(.accent)
                } else {
                    download.buttonStyle(.quiet)
                }
            case .partial:
                Button("Resume", systemImage: "arrow.down.circle") { library.download(model) }
                    .buttonStyle(.accent)
                deleteButton
            case .damaged:
                repairButton
                deleteButton
            case .installed:
                if !isActive {
                    Button("Use model", systemImage: "checkmark.circle") { library.select(model) }
                        .buttonStyle(.accent)
                } else if case .failed = library.engineState {
                    // Also covers files that changed without a change in size, which only loading notices.
                    repairButton
                }
                deleteButton
            }
        }
    }

    private var repairButton: some View {
        Button("Repair", systemImage: "wrench.adjustable") { library.download(model) }.buttonStyle(.accent)
    }

    private var deleteButton: some View {
        Button("Delete", systemImage: "trash", role: .destructive, action: delete).buttonStyle(.quiet)
    }
}

private struct CapsuleProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.label
            Capsule().fill(EzraTheme.raised)
                .overlay(alignment: .leading) {
                    GeometryReader { space in
                        Capsule().fill(EzraTheme.accent)
                            .frame(width: space.size.width * (configuration.fractionCompleted ?? 0))
                    }
                }
                .frame(height: 6)
                .clipShape(.capsule)
        }
    }
}
