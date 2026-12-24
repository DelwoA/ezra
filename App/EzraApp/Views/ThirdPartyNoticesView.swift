import SwiftUI

/// The licences of other people's work, which require that their text comes with the app.
struct ThirdPartyNoticesView: View {
    private let paragraphs: [String]

    init() {
        let file = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md")
        let text = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        // The title is on the page already.
        paragraphs = text.components(separatedBy: "\n\n").dropFirst()
            .map { $0.trimmingCharacters(in: .newlines) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    let paragraph = paragraphs[index]
                    if paragraph.hasPrefix("#") {
                        Text(verbatim: paragraph.trimmingCharacters(in: ["#", " "])).font(.headline)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text(verbatim: paragraph).font(.footnote).foregroundStyle(EzraTheme.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .endsAboveTabBar()
        .background(EzraTheme.page)
        .navigationTitle("Third-party notices")
        .navigationBarTitleDisplayMode(.inline)
    }
}
