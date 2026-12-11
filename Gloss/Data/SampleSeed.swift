import Foundation
import SwiftData

/// Sample Word Book, history and searches for previews and CI screenshots.
enum SampleSeed {
    static func fill(_ context: ModelContext, now: Date = .now) {
        // word, Leitner box, due for review now?
        let saved: [(String, Int, Bool)] = [
            ("ephemeral", 2, true),
            ("serendipity", 1, true),
            ("meticulous", 3, true),
            ("ubiquitous", 4, false),
            ("resilient", 5, false),
            ("pragmatic", 4, false),
        ]
        // The word-page screenshot shows "Save to Word Book", as in the design.
        let skip: Set<String> = LaunchOptions.current.screen == .word ? [LaunchOptions.sampleWord] : []
        for (i, (word, box, due)) in saved.enumerated() where !skip.contains(word) {
            let item = SavedWord(word: word, now: now.addingTimeInterval(Double(-i) * 3600))
            item.box = box
            item.due = due ? now.addingTimeInterval(-60) : Leitner.dueDate(box: box, from: now)
            context.insert(item)
        }
        for (i, word) in ["serendipity", "meticulous", "ubiquitous", "resilient"].enumerated() {
            context.insert(HistoryItem(word: word, viewed: now.addingTimeInterval(Double(-i) * 600)))
        }
        for (i, query) in ["serendipity", "meticulous", "ubiquitous", "pragmatic"].enumerated() {
            context.insert(RecentSearch(query: query, date: now.addingTimeInterval(Double(-i) * 600)))
        }
        try? context.save()
    }
}
