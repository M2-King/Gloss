import SwiftData
import SwiftUI

/// "See All" from Today: every word the user has opened, newest first.
struct HistoryView: View {
    @Environment(\.dictionary) private var dictionary
    @Query(sort: \HistoryItem.viewed, order: .reverse) private var history: [HistoryItem]
    @State private var entries: [EntrySummary] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle("Recent")
                    .padding(.top, 8)
                GroupedCard(items: entries) { entry in
                    NavigationLink(value: Route.word(entry.word)) {
                        WordRow(word: entry.word, meaning: entry.shortDef.asListMeaning)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .background(GlossBackground())
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: history.map(\.word), initial: true) { _, words in
            let found = dictionary.summaries(words: words)
            entries = words.compactMap { found[$0] }
        }
    }
}
