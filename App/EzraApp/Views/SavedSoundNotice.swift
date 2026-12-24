import SwiftUI

/// Shown once to people who used the app before it saved recordings. They were told that it never does.
struct SavedSoundNotice: View {
    let services: AppServices

    var body: some View {
        if services.onboarding.owesSavedSoundNotice {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your dictations no longer get lost")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("saved-notice")
                Text(
                    "From now on, \(services.identity.displayName) keeps the recording of a dictation in a protected file until its text is ready. If iOS closes the app in the middle, you can still get the text. The recording never leaves this iPhone, and after a day the app deletes it the next time it runs."
                )
                .font(.subheadline)
                .foregroundStyle(EzraTheme.secondary)
                Button("OK") { withAnimation { services.onboarding.readSavedSoundNotice() } }
                    .buttonStyle(.accent)
                    .accessibilityIdentifier("saved-notice-ok")
            }
            .card()
            .accessibilityElement(children: .contain)
        }
    }
}
