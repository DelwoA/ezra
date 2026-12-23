import SwiftUI

/// A row that becomes a column when the text is too large to stand side by side.
struct AdaptiveRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { content }
            VStack(alignment: .leading) { content }
        }
    }
}
