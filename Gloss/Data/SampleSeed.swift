import Foundation
import SwiftData

/// Sample Word Book, history and searches for previews and CI screenshots.
enum SampleSeed {
    static func fill(_ context: ModelContext, now: Date = .now) {
        // word, Leitner box, minutes overdue (nil = not due yet). Review takes
        // the most overdue first, so it opens on "meticulous" as in the design.
        let saved: [(String, Int, Double?)] = [
            ("ephemeral", 2, 2),
            ("serendipity", 1, 1),
            ("meticulous", 3, 3),
            ("ubiquitous", 4, nil),
            ("resilient", 5, nil),
            ("pragmatic", 4, nil),
        ]
        // The word-page screenshot shows "Save to Word Book", as in the design.
        let skip: Set<String> = LaunchOptions.current.screen == .word ? [LaunchOptions.sampleWord] : []
        for (i, (word, box, overdue)) in saved.enumerated() where !skip.contains(word) {
            let item = SavedWord(word: word, now: now.addingTimeInterval(Double(-i) * 3600))
            item.box = box
            if let overdue {
                item.due = now.addingTimeInterval(-overdue * 60)
            } else {
                item.due = Leitner.dueDate(box: box, from: now)
            }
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
