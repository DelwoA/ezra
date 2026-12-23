import EzraIPC
import SwiftUI

struct StatusView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var status = Result { try AppStatus.current() }
    @State private var sample = ""

    var body: some View {
        NavigationStack {
            Form {
                switch status {
                case .success(let status):
                    identity(status.identity)
                    keyboard(status.keyboard)
                case .failure(let error):
                    // Only a broken build gets here, so this message is for developers.
                    Section("Broken build") { Text(String(describing: error)) }
                }
            }
            .navigationTitle((try? status.get().identity.displayName) ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            // The keyboard may have run while the app was in the background.
            if phase == .active { status = Result { try AppStatus.current() } }
        }
    }

    private func identity(_ identity: AppIdentity) -> some View {
        Section("Identity") {
            LabeledContent("Bundle ID", value: identity.bundleIDBase)
            LabeledContent("App Group", value: identity.appGroupID)
            LabeledContent("URL scheme", value: identity.urlScheme)
        }
    }

    private func keyboard(_ keyboard: AppStatus.Keyboard) -> some View {
        Section {
            switch keyboard {
            case .noSharedFolder: LabeledContent("Status", value: "No App Group in this build")
            case .notSeen: LabeledContent("Status", value: "Not seen with Full Access yet")
            case .lastSeen(let date):
                LabeledContent("Last seen") { Text(date, format: .dateTime.hour().minute().second()) }
            case .unreadable: LabeledContent("Status", value: "Shared file cannot be read")
            }
            TextField("Try the keyboard here", text: $sample)
                .accessibilityIdentifier("sample")
        } header: {
            Text("Keyboard")
        } footer: {
            Text("Add it in Settings, General, Keyboard, Keyboards. Dictation is not built yet.")
        }
    }
}
