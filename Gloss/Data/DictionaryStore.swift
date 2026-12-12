import Foundation
import GRDB
import SwiftUI

/// Read-only access to the bundled dictionary (gloss.sqlite, SQLite + FTS5).
nonisolated final class DictionaryStore: Sendable {
    static let shared: DictionaryStore = {
        do {
            return try DictionaryStore(url: DictionaryStore.bundledURL())
        } catch {
            fatalError("Could not open the dictionary: \(error)")
        }
    }()

    let isSample: Bool
    /// Read-only; also used by phrase search (PhraseSearch.swift).
    let dbQueue: DatabaseQueue
    private let headwordIndex = HeadwordIndex()

    init(url: URL) throws {
        var config = Configuration()
        config.readonly = true
        config.label = "Dictionary"
        dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        isSample = url.lastPathComponent.contains("sample")
    }

    /// The full dictionary when it is bundled, otherwise the small sample
    /// (SwiftUI previews, local builds without the release asset, screenshots).
    static func bundledURL() -> URL {
        let wantsSample = LaunchOptions.current.usesSampleData
        if !wantsSample, let full = Bundle.main.url(forResource: "gloss", withExtension: "sqlite") {
            return full
        }
        guard let sample = Bundle.main.url(forResource: "gloss-sample", withExtension: "sqlite") else {
            fatalError("No dictionary in the app bundle")
        }
        return sample
    }

    // MARK: Entries

    static let summaryColumns =
        "id, word, zipf, band, pos, short_def, ipa_uk, ipa_us, syllables, stress, register"

    static func summary(_ row: Row) -> EntrySummary {
        let syllables: String? = row["syllables"]
        return EntrySummary(
            id: row["id"],
            word: row["word"],
            zipf: row["zipf"],
            band: FrequencyBand(rawValue: row["band"]) ?? .rare,
            pos: row["pos"],
            shortDef: row["short_def"],
            ipaUK: row["ipa_uk"],
            ipaUS: row["ipa_us"],
            syllables: syllables?.split(separator: "|").map(String.init) ?? [],
            stress: row["stress"],
            register: row["register"]
        )
    }

    func summary(id: Int64) -> EntrySummary? {
        try? dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT \(Self.summaryColumns) FROM entry WHERE id = ?", arguments: [id])
                .map(Self.summary)
        }
    }

    /// Finds a headword by its spelling, then by an inflected form (ran -> run).
    func summary(word: String) -> EntrySummary? {
        try? dbQueue.read { db in
            if let row = try Row.fetchOne(db, sql: """
                SELECT \(Self.summaryColumns) FROM entry WHERE word = ?
                UNION ALL
                SELECT * FROM (SELECT \(Self.summaryColumns) FROM entry WHERE word = ? COLLATE NOCASE ORDER BY id)
                LIMIT 1
                """, arguments: [word, word]) {
                return Self.summary(row)
            }
            return try Row.fetchOne(db, sql: """
                SELECT \(Self.summaryColumns) FROM entry
                WHERE id = (SELECT entry_id FROM form WHERE form = ? ORDER BY entry_id LIMIT 1)
                """, arguments: [Self.normalize(word)]).map(Self.summary)
        }
    }

    func summaries(words: [String]) -> [String: EntrySummary] {
        var out: [String: EntrySummary] = [:]
        for word in words where out[word] == nil {
            if let s = summary(word: word) { out[word] = s }
        }
        return out
    }

    func entry(id: Int64) -> Entry? {
        try? dbQueue.read { db -> Entry? in
            guard let summaryRow = try Row.fetchOne(
                db, sql: "SELECT \(Self.summaryColumns) FROM entry WHERE id = ?", arguments: [id]) else { return nil }
            let summary = Self.summary(summaryRow)
            let senses = try Row.fetchAll(db, sql: """
                SELECT ord, pos, def, ex1, ex2, domain, register FROM sense WHERE entry_id = ? ORDER BY ord
                """, arguments: [id]).map { row -> Sense in
                let ex1: String? = row["ex1"]
                let ex2: String? = row["ex2"]
                let examples = [ex1, ex2].compactMap { $0 }
                return Sense(id: row["ord"], pos: row["pos"], definition: row["def"], examples: examples,
                             domain: row["domain"], register: row["register"])
            }
            let related = try Row.fetchAll(db, sql: """
                SELECT r.kind, r.word, r.target_id, t.short_def, d.note
                FROM relation r
                LEFT JOIN entry t ON t.id = r.target_id
                LEFT JOIN difference d ON d.entry_id = r.entry_id AND d.synonym = r.word
                WHERE r.entry_id = ? ORDER BY r.kind, r.ord
                """, arguments: [id])
            func words(_ kind: Int) -> [RelatedWord] {
                related.filter { ($0["kind"] as Int) == kind }.map {
                    RelatedWord(word: $0["word"], targetID: $0["target_id"], note: $0["note"], meaning: $0["short_def"])
                }
            }
            var origin: [OriginStep] = []
            if let json = try String.fetchOne(db, sql: "SELECT steps FROM etymology WHERE entry_id = ?", arguments: [id]),
               let data = json.data(using: .utf8),
               let steps = try? JSONDecoder().decode([[String]].self, from: data) {
                origin = steps.compactMap { $0.count == 2 ? OriginStep(language: $0[0], text: $0[1]) : nil }
            }
            let forms = try String.fetchAll(db, sql: "SELECT form FROM form WHERE entry_id = ?", arguments: [id])
            return Entry(summary: summary, senses: senses, synonyms: words(0), antonyms: words(1),
                         collocations: words(3).map(\.word), origin: origin, forms: forms)
        }
    }

    func firstExample(id: Int64) -> String? {
        try? dbQueue.read { db in
            try String.fetchOne(db, sql: """
                SELECT ex1 FROM sense WHERE entry_id = ? AND ex1 IS NOT NULL ORDER BY ord LIMIT 1
                """, arguments: [id])
        }
    }

    func meta(_ key: String) -> String? {
        try? dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = ?", arguments: [key])
        }
    }

    // MARK: Search

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Prefix search on headwords and inflected forms. Exact matches come first,
    /// then the most frequent words (term ids follow frequency, so no sorting).
    func search(_ query: String, limit: Int = 21) -> [SearchHit] {
        let q = Self.normalize(query)
        let tokens = q.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        guard !tokens.isEmpty else { return [] }
        let fts = "^\"" + tokens.joined(separator: " ") + "\"*"
        return (try? dbQueue.read { db -> [SearchHit] in
            var seen = Set<Int64>()
            var ids: [(Int64, String?)] = []
            let exact = try Row.fetchAll(db, sql: """
                SELECT entry_id, kind, term FROM term WHERE term = ? ORDER BY kind, id
                """, arguments: [q])
            let prefix = try Row.fetchAll(db, sql: """
                SELECT t.entry_id, t.kind, t.term FROM term_fts JOIN term t ON t.id = term_fts.rowid
                WHERE term_fts MATCH ? LIMIT ?
                """, arguments: [fts, limit * 3])
            for row in exact + prefix {
                let id: Int64 = row["entry_id"]
                guard seen.insert(id).inserted else { continue }
                let kind: Int = row["kind"]
                let term: String = row["term"]
                ids.append((id, kind == 1 ? term : nil))
                if ids.count == limit { break }
            }
            guard !ids.isEmpty else { return [] }
            let rows = try Row.fetchAll(db, sql: """
                SELECT \(Self.summaryColumns) FROM entry WHERE id IN (\(ids.map { String($0.0) }.joined(separator: ",")))
                """)
            let byID = Dictionary(uniqueKeysWithValues: rows.map { (($0["id"] as Int64), Self.summary($0)) })
            return ids.compactMap { id, form in byID[id].map { SearchHit(entry: $0, matchedForm: form) } }
        }) ?? []
    }

    /// Close spellings for a query with no matches ("recieve" -> "receive").
    func suggestions(for query: String, limit: Int = 5) -> [EntrySummary] {
        let q = Self.normalize(query)
        guard q.count >= 3 else { return [] }
        let words = headwordIndex.words {
            (try? self.dbQueue.read { db in
                try Row.fetchAll(db, sql: "SELECT id, word FROM entry WHERE word NOT LIKE '% %' ORDER BY id")
                    .map { (($0["id"] as Int64), ($0["word"] as String).lowercased()) }
            }) ?? []
        }
        let target = Array(q)
        var best: [(distance: Int, id: Int64)] = []
        let maxDistance = q.count <= 4 ? 1 : 2
        for (id, word) in words where abs(word.count - target.count) <= maxDistance {
            let d = Self.editDistance(target, Array(word), limit: maxDistance)
            if d <= maxDistance {
                best.append((d, id))
                if best.count > 400 { break }
            }
        }
        best.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.id < $1.id }
        return best.prefix(limit).compactMap { summary(id: $0.id) }
    }

    /// Damerau-Levenshtein distance with an early exit above `limit`.
    static func editDistance(_ a: [Character], _ b: [Character], limit: Int) -> Int {
        if a == b { return 0 }
        let n = a.count, m = b.count
        if n == 0 || m == 0 { return max(n, m) }
        var prev2 = [Int](repeating: 0, count: m + 1)
        var prev = Array(0...m)
        var cur = [Int](repeating: 0, count: m + 1)
        for i in 1...n {
            cur[0] = i
            var rowMin = cur[0]
            for j in 1...m {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var v = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    v = min(v, prev2[j - 2] + 1)
                }
                cur[j] = v
                rowMin = min(rowMin, v)
            }
            if rowMin > limit { return limit + 1 }
            prev2 = prev
            prev = cur
        }
        return prev[m]
    }

    // MARK: Tap-to-look-up

    /// Resolves the words of a text to entries. An inflected form opens its base
    /// word ("ran" -> run) unless the form is also a more frequent headword.
    func links(for tokens: Set<String>) -> [String: TokenLink] {
        let lowered = Array(Set(tokens.map { Self.normalize($0) })).filter { !$0.isEmpty }
        guard !lowered.isEmpty else { return [:] }
        return (try? dbQueue.read { db -> [String: TokenLink] in
            var out: [String: TokenLink] = [:]
            var bestZipf: [String: Double] = [:]
            let placeholders = databaseQuestionMarks(count: lowered.count)
            let args = StatementArguments(lowered)
            let headwords = try Row.fetchAll(db, sql: """
                SELECT t.term, e.id, e.word, e.zipf, e.band FROM term t JOIN entry e ON e.id = t.entry_id
                WHERE t.kind = 0 AND t.term IN (\(placeholders)) ORDER BY e.id
                """, arguments: args)
            for row in headwords {
                let term: String = row["term"]
                if out[term] == nil {
                    out[term] = TokenLink(entryID: row["id"], word: row["word"],
                                          band: FrequencyBand(rawValue: row["band"]) ?? .rare)
                    bestZipf[term] = row["zipf"]
                }
            }
            let lemmas = try Row.fetchAll(db, sql: """
                SELECT f.form, e.id, e.word, e.zipf, e.band FROM form f JOIN entry e ON e.id = f.entry_id
                WHERE f.form IN (\(placeholders)) ORDER BY e.id
                """, arguments: args)
            for row in lemmas {
                let form: String = row["form"]
                let zipf: Double = row["zipf"]
                if zipf > (bestZipf[form] ?? -1) {
                    out[form] = TokenLink(entryID: row["id"], word: row["word"],
                                          band: FrequencyBand(rawValue: row["band"]) ?? .rare)
                    bestZipf[form] = zipf
                }
            }
            return out
        }) ?? [:]
    }

    // MARK: Word of the Day

    /// A deterministic pick per calendar day from Less common words with an example.
    func wordOfTheDay(for date: Date = .now, calendar: Calendar = .current) -> EntrySummary? {
        guard let id = try? dbQueue.read({ db -> Int64? in
            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM wotd") ?? 0
            guard count > 0 else { return nil }
            let epochText = try String.fetchOne(db, sql: "SELECT value FROM meta WHERE key = 'wotd_epoch'") ?? "2026-01-01"
            let parts = epochText.split(separator: "-").compactMap { Int($0) }
            var components = DateComponents()
            components.year = parts.first ?? 2026
            components.month = parts.count > 1 ? parts[1] : 1
            components.day = parts.count > 2 ? parts[2] : 1
            let epoch = calendar.date(from: components) ?? .distantPast
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: epoch),
                                               to: calendar.startOfDay(for: date)).day ?? 0
            let index = ((days % count) + count) % count
            return try Int64.fetchOne(db, sql: "SELECT entry_id FROM wotd WHERE day = ?", arguments: [index])
        }) else { return nil }
        return summary(id: id)
    }
}

/// Headwords loaded once, only when a search has no matches.
nonisolated private final class HeadwordIndex: @unchecked Sendable {
    private let lock = NSLock()
    private var cache: [(Int64, String)]?

    func words(load: () -> [(Int64, String)]) -> [(Int64, String)] {
        lock.lock()
        defer { lock.unlock() }
        if let cache { return cache }
        let loaded = load()
        cache = loaded
        return loaded
    }
}

private nonisolated struct DictionaryKey: EnvironmentKey {
    static let defaultValue: DictionaryStore = .shared
}

extension EnvironmentValues {
    nonisolated var dictionary: DictionaryStore {
        get { self[DictionaryKey.self] }
        set { self[DictionaryKey.self] = newValue }
    }
}
