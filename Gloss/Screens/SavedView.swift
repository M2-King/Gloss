import SwiftData
import SwiftUI

/// Saved (Word Book). Full layout comes in step 4; for now the list of saved words.
struct SavedView: View {
    var openReview: () -> Void = {}

    @Environment(\.dictionary) private var dictionary
    @Query(sort: \SavedWord.added, order: .reverse) private var saved: [SavedWord]
    @State private var entries: [EntrySummary] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle("Saved", below: "\(saved.count) words")
                        .padding(.top, 8)
                    if !entries.isEmpty {
                        GroupedCard(items: entries) { entry in
                            NavigationLink(value: Route.word(entry.word)) {
                                WordRow(word: entry.word, meaning: entry.shortDef.asListMeaning)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 18)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .background(GlossBackground())
            .toolbar(.hidden, for: .navigationBar)
            .glossDestinations()
        }
        .onChange(of: saved.map(\.word), initial: true) { _, words in
            let found = dictionary.summaries(words: words)
            entries = words.compactMap { found[$0] }
        }
    }
}
