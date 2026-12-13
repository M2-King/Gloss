import Foundation
import GRDB

/// What a search of two or more words shows ("occasional showers"), in this order.
nonisolated struct PhraseResults: Equatable, Sendable {
    /// 7+ words, or ends with . ? ! — then there is no meaning card and only the
    /// hard words are listed. Anything else of 2+ words is a phrase.
    var isSentence = false
    /// a. Phrase headwords that match, or contain all the words in order ("give up").
    var phrases: [EntrySummary] = []
    /// b. Example sentences that contain the phrase, in any inflection.
    var examples: [ExampleHit] = []
    /// c. Each content word with its meaning (a sentence: only Less common and Rare words).
    var words: [EntrySummary] = []
    /// The phrase headword that is the typed phrase itself ("break the ice", or
    /// "broke the ice"). Search shows its definition in the meaning card.
    var exact: EntrySummary?
    /// The spellings searched for each word (showers: showers, shower, …), to
    /// bold the phrase in the example sentences.
    var spellings: [[String]] = []

    var isEmpty: Bool { phrases.isEmpty && examples.isEmpty && words.isEmpty }
}

/// An example sentence and the headword it belongs to.
nonisolated struct ExampleHit: Identifiable, Hashable, Sendable {
    /// Its example_fts rowid: entry_id * 16 + sense ord * 2 + (0 for ex1, 1 for ex2).
    let id: Int64
    let text: String
    let entry: EntrySummary
}

/// Turning the typed text into words. tools/show_entry.py --phrase runs the same
/// steps in Python, against the full database.
nonisolated enum PhraseQuery {
    /// Skipped in "Word by word". Keep in step with FUNCTION_WORDS in tools/show_entry.py.
    static let functionWords: Set<String> = Set("""
        a an the of to in on at by for from with about as into onto than and or but nor if so because \
        that this these those is are was were be been being am do does did have has had will would can \
        could shall should may might must i you he she it we they me him her us them my your his its our \
        their there here not no some any each every what which who whom whose when where why how \
        it's i'm you're he's she's we're they're i've you've we've they've i'd you'd he'd she'd we'd \
        they'd i'll you'll he'll she'll we'll they'll isn't aren't wasn't weren't don't doesn't didn't \
        can't couldn't won't wouldn't shouldn't haven't hasn't hadn't let's that's there's what's
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Spellings tried per word in the example search, and phrase spellings per query.
    static let maxVariants = 8
    static let maxPhrases = 48

    /// Lowercase words: punctuation stripped, spaces collapsed, apostrophes and
    /// hyphens kept inside words ("don't", "well-known").
    static func words(_ text: String) -> [String] {
        let lowered = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let cleaned = String(lowered.map { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "-" ? $0 : " " })
        let edges = CharacterSet(charactersIn: "'-")
        return cleaned.split(separator: " ")
            .map { $0.trimmingCharacters(in: edges) }
            .filter { !$0.isEmpty }
    }

    /// Two or more words use phrase search; one word uses the normal search.
    static func isPhrase(_ text: String) -> Bool { words(text).count >= 2 }

    static func looksLikeSentence(_ text: String, wordCount: Int) -> Bool {
        if wordCount >= 7 { return true }
        guard let last = text.trimmingCharacters(in: .whitespacesAndNewlines).last else { return false }
        return ".?!".contains(last)
    }

    /// Hyphens split words for matching (take-off ~ take off), as FTS5's tokenizer does.
    static func matchTokens(_ words: [String]) -> [String] {
        words.flatMap { $0.split(separator: "-").map(String.init) }
    }

    /// A string for an FTS5 query.
    static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

nonisolated extension DictionaryStore {
    /// Search for two or more words. Nil for a single word (use `search`).
    func phraseSearch(_ text: String) -> PhraseResults? {
        let typed = PhraseQuery.words(text)
        guard typed.count >= 2 else { return nil }
        let isSentence = PhraseQuery.looksLikeSentence(text, wordCount: typed.count)
        return try? dbQueue.read { db -> PhraseResults in
            typealias Base = (id: Int64, word: String)

            func headword(_ token: String) throws -> (id: Int64, zipf: Double)? {
                guard let row = try Row.fetchOne(db, sql: """
                    SELECT e.id, e.zipf FROM term t JOIN entry e ON e.id = t.entry_id
                    WHERE t.term = ? AND t.kind = 0 ORDER BY e.id LIMIT 1
                    """, arguments: [token]) else { return nil }
                let id: Int64 = row["id"]
                let zipf: Double = row["zipf"]
                return (id, zipf)
            }

            /// Base words of an inflected form (showers -> shower), at most two. A word
            /// that is itself a headword only maps to more frequent ones (not the -> thee).
            func lemmas(_ token: String, head: (id: Int64, zipf: Double)?) throws -> [Base] {
                let rows = try Row.fetchAll(db, sql: """
                    SELECT e.id, lower(e.word) AS word, e.zipf FROM form f JOIN entry e ON e.id = f.entry_id
                    WHERE f.form = ? ORDER BY e.zipf DESC, e.id
                    """, arguments: [token])
                var out: [Base] = []
                for row in rows {
                    let word: String = row["word"]
                    let zipf: Double = row["zipf"]
                    guard !word.contains(" "), !word.contains("-") else { continue }
                    if let head, zipf <= head.zipf { continue }
                    let id: Int64 = row["id"]
                    out.append((id: id, word: word))
                    if out.count == 2 { break }
                }
                return out
            }

            // Possessives: committee's -> committee (unless the whole word is a headword).
            var words: [String] = []
            for word in typed {
                if word.hasSuffix("'s"), word.count > 3, try headword(word) == nil {
                    words.append(String(word.dropLast(2)))
                } else {
                    words.append(word)
                }
            }
            let tokens = PhraseQuery.matchTokens(words)
            guard !tokens.isEmpty else { return PhraseResults(isSentence: isSentence) }

            // Each word: itself and its base words (alts), plus their inflected forms (variants).
            var alts: [[String]] = []
            var variants: [[String]] = []
            var lemmaIDs: [Int64] = []
            for token in tokens {
                let head = try headword(token)
                var bases: [Base] = []
                if let head { bases.append((id: head.id, word: token)) }
                var alt = [token]
                for lemma in try lemmas(token, head: head) {
                    bases.append(lemma)
                    if !alt.contains(lemma.word) { alt.append(lemma.word) }
                }
                alts.append(alt)
                if !PhraseQuery.functionWords.contains(token) {
                    for base in bases where !lemmaIDs.contains(base.id) { lemmaIDs.append(base.id) }
                }
                var forms = alt
                for base in bases {
                    // Forms that start like the base word (took, taken, taking), shortest
                    // first; this skips abbreviations and misspellings listed as forms.
                    let found = try String.fetchAll(db, sql: """
                        SELECT form FROM form WHERE entry_id = ? AND substr(form, 1, 1) = ?
                        ORDER BY length(form), form
                        """, arguments: [base.id, String(base.word.prefix(1))])
                    for form in found where !forms.contains(form) && !form.contains(" ") && !form.contains("-") {
                        forms.append(form)
                    }
                }
                variants.append(Array(forms.prefix(PhraseQuery.maxVariants)))
            }

            // a. Phrase headwords with all the words in order. The last word may be
            // unfinished ("give u"), but only when no phrase has it in full.
            let lastIndex = alts.count - 1
            let termQuery = alts.enumerated().map { index, alt -> String in
                var terms = alt.map(PhraseQuery.quoted)
                if index == lastIndex { terms.append(PhraseQuery.quoted(tokens[index]) + "*") }
                return "(" + terms.joined(separator: " OR ") + ")"
            }.joined(separator: " AND ")
            let termRows = try Row.fetchAll(db, sql: """
                SELECT t.term, t.entry_id FROM term_fts JOIN term t ON t.id = term_fts.rowid
                WHERE term_fts MATCH ? AND t.kind = 0 ORDER BY t.id LIMIT 200
                """, arguments: [termQuery])
            func inOrder(_ term: String, prefix: Bool) -> Bool {
                let parts = PhraseQuery.matchTokens(PhraseQuery.words(term))
                guard parts.count >= 2 else { return false }
                var next = 0
                for part in parts where next < alts.count {
                    if alts[next].contains(part)
                        || (prefix && next == lastIndex && part.hasPrefix(tokens[lastIndex])) {
                        next += 1
                    }
                }
                return next == alts.count
            }
            let candidates = termRows.map { (term: $0["term"] as String, id: $0["entry_id"] as Int64) }
            var matched = candidates.filter { inOrder($0.term, prefix: false) }
            if matched.isEmpty { matched = candidates.filter { inOrder($0.term, prefix: true) } }
            // The phrase itself, word for word, in any of the typed words' base forms
            // ("kicked the bucket" is "kick the bucket").
            func isExact(_ term: String) -> Bool {
                let parts = PhraseQuery.matchTokens(PhraseQuery.words(term))
                return parts.count == alts.count && parts.indices.allSatisfy { alts[$0].contains(parts[$0]) }
            }
            matched.sort { a, b in
                let ea = isExact(a.term), eb = isExact(b.term)
                return ea != eb ? ea : a.id < b.id
            }
            var phraseIDs: [Int64] = []
            for match in matched where !phraseIDs.contains(match.id) {
                phraseIDs.append(match.id)
                if phraseIDs.count == 8 { break }
            }
            let exactID = matched.first(where: { isExact($0.term) })?.id

            // b. Example sentences with the phrase in any inflection, the phrase's own
            // entries and the words' base entries first, then the most frequent headwords.
            func combinations(_ lists: [[String]]) -> Int {
                lists.reduce(1) { min($0 * max($1.count, 1), PhraseQuery.maxPhrases + 1) }
            }
            var pick = variants
            if combinations(pick) > PhraseQuery.maxPhrases { pick = alts }
            if combinations(pick) > PhraseQuery.maxPhrases { pick = tokens.map { [$0] } }
            var spellings: [[String]] = [[]]
            for options in pick {
                spellings = spellings.flatMap { start in options.map { start + [$0] } }
            }
            let exampleQuery = spellings
                .map { PhraseQuery.quoted($0.joined(separator: " ")) }
                .joined(separator: " OR ")
            var rowids: [Int64] = []
            for id in phraseIDs + lemmaIDs {
                rowids += try Int64.fetchAll(db, sql: """
                    SELECT rowid FROM example_fts WHERE example_fts MATCH ? AND rowid BETWEEN ? AND ?
                    """, arguments: [exampleQuery, id * 16, id * 16 + 15])
            }
            rowids += try Int64.fetchAll(db, sql: """
                SELECT rowid FROM example_fts WHERE example_fts MATCH ? ORDER BY rowid LIMIT 40
                """, arguments: [exampleQuery])
            var exampleRows: [(rowid: Int64, entryID: Int64, text: String)] = []
            var perEntry: [Int64: Int] = [:]
            var seen = Set<Int64>()
            for rowid in rowids {
                let entryID = rowid >> 4
                guard seen.insert(rowid).inserted, perEntry[entryID, default: 0] < 2 else { continue }
                guard let row = try Row.fetchOne(db, sql: "SELECT ex1, ex2 FROM sense WHERE entry_id = ? AND ord = ?",
                                                 arguments: [entryID, (rowid >> 1) & 7]) else { continue }
                let text: String? = rowid & 1 == 1 ? row["ex2"] : row["ex1"]
                guard let text else { continue }
                perEntry[entryID, default: 0] += 1
                exampleRows.append((rowid, entryID, text))
                if exampleRows.count == 8 { break }
            }

            // c. Word by word: a headword, or the base word of a form when that is more
            // frequent (as tap-to-look-up does). A sentence lists only the hard words.
            var wordIDs: [Int64] = []
            for word in words where !PhraseQuery.functionWords.contains(word) {
                guard let chosen = try Self.baseEntry(word, db: db), !wordIDs.contains(chosen.id) else { continue }
                if isSentence && chosen.band == FrequencyBand.common.rawValue { continue }
                wordIDs.append(chosen.id)
            }

            // Summaries for everything shown, in one query.
            let allIDs = Set(phraseIDs + exampleRows.map { $0.entryID } + wordIDs + (exactID.map { [$0] } ?? []))
            var byID: [Int64: EntrySummary] = [:]
            if !allIDs.isEmpty {
                let rows = try Row.fetchAll(db, sql: """
                    SELECT \(Self.summaryColumns) FROM entry
                    WHERE id IN (\(allIDs.map { String($0) }.joined(separator: ",")))
                    """)
                for row in rows {
                    let summary = Self.summary(row)
                    byID[summary.id] = summary
                }
            }
            return PhraseResults(
                isSentence: isSentence,
                phrases: phraseIDs.compactMap { byID[$0] },
                examples: exampleRows.compactMap { row in
                    byID[row.entryID].map { ExampleHit(id: row.rowid, text: row.text, entry: $0) }
                },
                words: wordIDs.compactMap { byID[$0] },
                exact: exactID.flatMap { byID[$0] },
                spellings: variants
            )
        }
    }

    /// The entry a typed word stands for: its headword, or the base word of a
    /// form when that is more frequent (showers -> shower, ran -> run), as
    /// tap-to-look-up does.
    static func baseEntry(_ word: String, db: Database) throws -> (id: Int64, zipf: Double, band: Int)? {
        var best: (id: Int64, zipf: Double, band: Int)?
        if let row = try Row.fetchOne(db, sql: """
            SELECT e.id, e.zipf, e.band FROM term t JOIN entry e ON e.id = t.entry_id
            WHERE t.kind = 0 AND t.term = ? ORDER BY e.id LIMIT 1
            """, arguments: [word]) {
            let id: Int64 = row["id"]
            let zipf: Double = row["zipf"]
            let band: Int = row["band"]
            best = (id, zipf, band)
        }
        for row in try Row.fetchAll(db, sql: """
            SELECT e.id, e.zipf, e.band FROM form f JOIN entry e ON e.id = f.entry_id
            WHERE f.form = ? ORDER BY e.id
            """, arguments: [word]) {
            let zipf: Double = row["zipf"]
            if zipf > (best?.zipf ?? -1) {
                let id: Int64 = row["id"]
                let band: Int = row["band"]
                best = (id, zipf, band)
            }
        }
        return best
    }

    /// The dictionary's help for a whole-phrase meaning: the content words (for
    /// chips), each one's first sense (grounding for the model) and every typed
    /// word's forms (for the phrase-in-sentence check).
    func phraseHelp(_ phrase: String) -> PhraseHelp {
        let typed = PhraseQuery.words(phrase)
        return (try? dbQueue.read { db -> PhraseHelp in
            var help = PhraseHelp()
            var contentIDs: [Int64] = []
            var pending: [(word: String, senses: [Sense])] = []
            for word in typed {
                guard let base = try Self.baseEntry(word, db: db) else { continue }
                var forms = try Set(String.fetchAll(db, sql: "SELECT form FROM form WHERE entry_id = ?",
                                                    arguments: [base.id]).filter { !$0.contains(" ") })
                if let head = try String.fetchOne(db, sql: "SELECT lower(word) FROM entry WHERE id = ?",
                                                  arguments: [base.id]) {
                    forms.insert(head)
                }
                help.forms[word] = forms
                if !PhraseQuery.functionWords.contains(word), !contentIDs.contains(base.id),
                   contentIDs.count < ExplainRules.maxGroundingWords {
                    contentIDs.append(base.id)
                }
            }
            for id in contentIDs {
                guard let row = try Row.fetchOne(db, sql: "SELECT \(Self.summaryColumns) FROM entry WHERE id = ?",
                                                 arguments: [id]) else { continue }
                let summary = Self.summary(row)
                help.words.append(summary)
                // Simple English senses come first in the table.
                let senses = try Row.fetchAll(db, sql: """
                    SELECT ord, pos, def, ex1, ex2 FROM sense WHERE entry_id = ? ORDER BY ord
                    """, arguments: [id]).map { r -> Sense in
                    let ex1: String? = r["ex1"]
                    let ex2: String? = r["ex2"]
                    return Sense(id: r["ord"], pos: r["pos"], definition: r["def"],
                                 examples: [ex1, ex2].compactMap { $0 }, domain: nil, register: nil)
                }
                if !senses.isEmpty { pending.append((word: summary.word, senses: senses)) }
            }
            // The senses that fit: the one whose example has the phrase, or the first three.
            for (word, senses) in pending {
                let meanings = ExplainRules.groundingMeanings(senses: senses, phrase: phrase, extraForms: help.forms)
                help.grounding.append(GroundingWord(word: word, meanings: meanings))
            }
            return help
        }) ?? PhraseHelp()
    }
}
