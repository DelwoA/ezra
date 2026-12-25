import SwiftUI

/// Says once that the keyboard learns, because that is on without a question.
struct MemoryNotice: View {
    let services: AppServices
    let showMemory: () -> Void

    /// One notice at a time, and none that is not true.
    private var isShown: Bool {
        services.onboarding.owesMemoryNotice && !services.onboarding.owesSavedSoundNotice
            && services.settings.memory?.isOn == true
    }

    var body: some View {
        if isShown {
            VStack(alignment: .leading, spacing: 8) {
                Text("The keyboard learns from you")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("memory-notice")
                Text(
                    "It remembers words and phrases that you type and dictate more than once, and offers them to you. They stay on this iPhone. In Memory you can see them, change them, erase them, or turn this off."
                )
                .font(.subheadline)
                .foregroundStyle(EzraTheme.secondary)
                AdaptiveRow {
                    Button("Open Memory") {
                        services.onboarding.readMemoryNotice()
                        showMemory()
                    }
                    .buttonStyle(.accent)
                    .accessibilityIdentifier("memory-notice-open")
                    Button("OK") { withAnimation { services.onboarding.readMemoryNotice() } }
                        .buttonStyle(.quiet)
                        .accessibilityIdentifier("memory-notice-ok")
                }
            }
            .card()
            .accessibilityElement(children: .contain)
        }
    }
}
