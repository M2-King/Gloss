import Foundation
import SwiftData

/// A word in the Word Book, with its Leitner box (1...5).
/// Words are keyed by their spelling so they survive dictionary updates.
@Model
final class SavedWord {
    @Attribute(.unique) var word: String
    var box: Int
    var due: Date
    var added: Date
    var lastReviewed: Date?

    init(word: String, now: Date = .now) {
        self.word = word
        self.box = 1
        self.added = now
        self.due = Leitner.dueDate(box: 1, from: now)
    }

    /// Known in box 4 or higher.
    var isKnown: Bool { box >= Leitner.knownBox }
    /// The familiarity ring shows box / 5.
    var familiarity: Double { Double(box) / Double(Leitner.intervals.count) }
    func isDue(at date: Date = .now) -> Bool { due <= date }
}

/// A word the user opened, for the "Recent" list on Today.
@Model
final class HistoryItem {
    @Attribute(.unique) var word: String
    var viewed: Date

    init(word: String, viewed: Date = .now) {
        self.word = word
        self.viewed = viewed
    }
}

/// A search the user made, shown as chips when the search field is empty.
@Model
final class RecentSearch {
    @Attribute(.unique) var query: String
    var date: Date

    init(query: String, date: Date = .now) {
        self.query = query
        self.date = date
    }
}

/// A phrase in the Word Book that is not a dictionary entry ("occasional
/// showers"), with Apple Intelligence's meaning and, when saved from
/// "In a sentence", the sentence and both of its meanings. Not reviewed.
@Model
final class SavedPhrase {
    @Attribute(.unique) var phrase: String
    /// The whole-phrase meaning from the search card ("" when saved from a sentence only).
    var meaning: String
    /// "" when saved from the search card.
    var sentence: String
    var inThisSentence: String
    var simpler: String
    var added: Date

    init(phrase: String, meaning: String = "", sentence: String = "", inThisSentence: String = "",
         simpler: String = "", added: Date = .now) {
        self.phrase = phrase
        self.meaning = meaning
        self.sentence = sentence
        self.inThisSentence = inThisSentence
        self.simpler = simpler
        self.added = added
    }
}

/// An answer from the on-device model, kept so the same lookup is instant and
/// works offline the next time. Keyed by ExplainRules.cacheKey (phrase,
/// sentence or empty, model version).
@Model
final class CachedExplanation {
    @Attribute(.unique) var key: String
    /// Phrase lookups.
    var meaning: String
    /// Sentence lookups.
    var inThisSentence: String
    var simpler: String
    var created: Date

    init(key: String, meaning: String = "", inThisSentence: String = "", simpler: String = "", created: Date = .now) {
        self.key = key
        self.meaning = meaning
        self.inThisSentence = inThisSentence
        self.simpler = simpler
        self.created = created
    }
}

/// Simple Leitner boxes with intervals of 1, 3, 7, 14 and 30 days.
nonisolated enum Leitner {
    static let intervals = [1, 3, 7, 14, 30]
    static let knownBox = 4

    static func dueDate(box: Int, from date: Date, calendar: Calendar = .current) -> Date {
        let days = intervals[min(max(box, 1), intervals.count) - 1]
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: days, to: start) ?? date
    }

    /// "I know it": up one box.
    static func knowIt(_ word: SavedWord, now: Date = .now) {
        word.box = min(word.box + 1, intervals.count)
        word.due = dueDate(box: word.box, from: now)
        word.lastReviewed = now
    }

    /// "Still learning": back to box 1.
    static func stillLearning(_ word: SavedWord, now: Date = .now) {
        word.box = 1
        word.due = dueDate(box: 1, from: now)
        word.lastReviewed = now
    }
}

enum UserStore {
    static let schema = Schema([SavedWord.self, HistoryItem.self, RecentSearch.self,
                                SavedPhrase.self, CachedExplanation.self])

    /// On-device store with no iCloud sync. The screenshot job gets an
    /// in-memory store filled with sample words instead.
    static func makeContainer() -> ModelContainer {
        do {
            if LaunchOptions.current.usesSampleData {
                let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                let container = try ModelContainer(for: schema, configurations: config)
                SampleSeed.fill(container.mainContext)
                return container
            }
            let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("Could not open the Word Book: \(error)")
        }
    }

    /// Records that a word page was opened.
    static func recordView(of word: String, in context: ModelContext, at date: Date = .now) {
        let descriptor = FetchDescriptor<HistoryItem>(predicate: #Predicate { $0.word == word })
        if let existing = try? context.fetch(descriptor).first {
            existing.viewed = date
        } else {
            context.insert(HistoryItem(word: word, viewed: date))
        }
    }

    static func recordSearch(_ query: String, in context: ModelContext, at date: Date = .now) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let descriptor = FetchDescriptor<RecentSearch>(predicate: #Predicate { $0.query == q })
        if let existing = try? context.fetch(descriptor).first {
            existing.date = date
        } else {
            context.insert(RecentSearch(query: q, date: date))
        }
    }

    static func savedWord(_ word: String, in context: ModelContext) -> SavedWord? {
        let descriptor = FetchDescriptor<SavedWord>(predicate: #Predicate { $0.word == word })
        return try? context.fetch(descriptor).first
    }
}
