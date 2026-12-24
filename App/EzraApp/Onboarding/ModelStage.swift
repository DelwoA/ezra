import EzraInference
import EzraSetup

/// Where the speech model stands, as the introduction and the home page show it.
enum ModelStage: Equatable {
    enum Problem: Equatable {
        case needsSpace(Int64)
        /// What has arrived is kept. The message is nil if the app was closed, or if the user paused it.
        case stopped(message: String?)
        /// All files are here, but the engine could not open them.
        case failed(message: String)
        case closedTheApp(hasSmallerModel: Bool)
    }

    case missing(Problem?)
    case downloading(Double)
    case preparing(isAfterUpdate: Bool)
    case ready
}

extension AppServices {
    var modelStage: ModelStage {
        #if DEBUG
            if let pretend = onboarding.pretendModel { return pretend.stage }
        #endif
        if !dictation.needsModel || library.hasUsableModel { return .ready }
        if case .preparing = library.engineState { return .preparing(isAfterUpdate: library.isAfterUpdate) }
        if !library.downloads.isEmpty { return .downloading(library.downloadFraction) }
        return .missing(modelProblem)
    }

    private var modelProblem: ModelStage.Problem? {
        if case .failed(_, let message) = library.engineState { return .failed(message: message) }
        if let notice = library.crashNotice {
            return .closedTheApp(hasSmallerModel: notice.suggestionID != nil)
        }
        guard let model = library.recommended else { return nil }
        if let shortfall = library.shortfalls[model.id] { return .needsSpace(shortfall) }
        let error = library.downloadErrors[model.id]
        if case .partial = library.states[model.id] { return .stopped(message: error) }
        return error.map { .stopped(message: $0) }
    }

    /// Everything the introduction and the home page tick off.
    var setup: SetupFacts {
        let model: SetupFacts.Model =
            switch modelStage {
            case .missing: .missing
            case .downloading: .downloading
            case .preparing: .preparing
            case .ready: .ready
            }
        let permission: SetupFacts.Microphone =
            switch microphone {
            case .notAsked: .notAsked
            case .denied: .denied
            case .granted: .allowed
            }
        return SetupFacts(model: model, microphone: permission, keyboard: onboarding.evidence)
    }

    /// Does what the missing model needs: starts the download, continues it, or opens the model again.
    func getModel() {
        #if DEBUG
            if let pretend = onboarding.pretendModel { return pretend.download() }
        #endif
        switch modelProblem {
        case .closedTheApp: library.retryAfterCrash()
        case .failed:
            if let id = settings.activeModelID, let model = library.catalog.model(id: id) {
                library.select(model)
            }
        case .needsSpace, .stopped, nil:
            if let model = library.recommended { library.download(model) }
        }
    }

    /// After a model that closed the app.
    func getSmallerModel() {
        guard let id = library.crashNotice?.suggestionID, let model = library.catalog.model(id: id) else {
            return
        }
        library.download(model)
    }
}

#if DEBUG
    import Observation

    /// A download that needs no network and takes seconds, for `--demo --onboarding`.
    @Observable
    final class PretendModel {
        private(set) var stage = ModelStage.missing(nil)

        func download() {
            guard stage == .missing(nil) else { return }
            stage = .downloading(0)
            Task {
                for step in 1...60 {
                    try? await Task.sleep(for: .milliseconds(200))
                    stage = .downloading(Double(step) / 60)
                }
                stage = .preparing(isAfterUpdate: false)
                try? await Task.sleep(for: .seconds(4))
                stage = .ready
            }
        }
    }
#endif
