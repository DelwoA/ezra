import EzraIPC
import UIKit

/// The M0 shell: one key that types a character, and the globe key. M2 replaces it with the Dictation Pad
/// and QWERTY.
final class KeyboardViewController: UIInputViewController {
    private static let testCharacter = "e"

    private let globeKey = UIButton(configuration: .gray())

    override func viewDidLoad() {
        super.viewDidLoad()

        var testConfiguration = UIButton.Configuration.filled()
        testConfiguration.title = "Type \"\(Self.testCharacter)\""
        let testKey = UIButton(
            configuration: testConfiguration,
            primaryAction: UIAction { [weak self] _ in self?.typeTestCharacter() })
        testKey.accessibilityIdentifier = "test-key"

        globeKey.configuration?.image = UIImage(systemName: "globe")
        globeKey.accessibilityLabel = "Next keyboard"
        globeKey.accessibilityIdentifier = "globe-key"
        // A tap switches to the next keyboard, and a long press shows the list.
        globeKey.addTarget(
            self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let row = UIStackView(arrangedSubviews: [globeKey, testKey])
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            row.heightAnchor.constraint(equalToConstant: 56),
            globeKey.widthAnchor.constraint(equalToConstant: 56),
        ])
    }

    override func viewWillLayoutSubviews() {
        // iOS shows its own globe key on some iPhones, and then this one must hide.
        globeKey.isHidden = !needsInputModeSwitchKey
        super.viewWillLayoutSubviews()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        recordSeen()
    }

    private func typeTestCharacter() {
        textDocumentProxy.insertText(Self.testCharacter)
    }

    /// Tells the app that the keyboard runs with Full Access. Typing must work without it, so a failure
    /// here is ignored.
    private func recordSeen() {
        guard hasFullAccess, let identity = try? AppIdentity(),
            let directory = IPCLocation.directory(appGroupID: identity.appGroupID)
        else { return }
        try? KeyboardStore(directory: directory).writeSeen(at: .now)
    }
}
