import Foundation

/// Dictionary meanings sent with the prompt as grounding ("shower: A shower is a light rain.").
nonisolated struct GroundingWord: Hashable, Sendable {
    let word: String
    /// The sense whose example has the phrase, or else the first three, as short glosses.
    let meanings: [String]
}

/// What the model and the "In a sentence" screen need from the dictionary for a
/// phrase (DictionaryStore.phraseHelp).
nonisolated struct PhraseHelp: Equatable, Sendable {
    /// The content words, for the "The words" chips (at most six).
    var words: [EntrySummary] = []
    /// Each content word's senses for the model (see ExplainRules.groundingMeanings).
    var grounding: [GroundingWord] = []
    /// Each typed word's forms in the dictionary (run: ran, running, runs), for
    /// the phrase-in-sentence check.
    var forms: [String: Set<String>] = [:]
}

/// Rules for whole-phrase meanings that don't need the model: limits, the
/// instructions and prompts, the phrase-in-sentence check, the answer checks and
/// the cache key. Unit tested in GlossTests/ExplainRulesTests.swift.
nonisolated enum ExplainRules {
    static let maxPhraseWords = 6
    static let maxSentenceWords = 40
    static let maxSentenceCharacters = 300
    static let maxAnswerWords = 30
    static let maxGroundingWords = 6
    /// Part of the cache key. Bump it when the instructions or prompts change, so
    /// old answers are not reused.
    static let promptVersion = "p2"

    /// The session's instructions (not part of the prompt).
    static let instructions = """
        You explain English phrases to people who are learning English.
        Write in simple English (CEFR A2–B1). Use short, common words.
        Explain the phrase as one idea, not word by word.
        Use only facts that are in the phrase or the sentence. Never add times, days, places, numbers, people or reasons that are not there.
        Do not start with "The phrase means". Do not use the phrase itself in the explanation.
        """

    /// Fixed answers for `-fmMock` (CI screenshots; the simulator has no model).
    enum Mock {
        static let meaning = "Short periods of rain that happen now and then, not all the time."
        static let inThisSentence = "This afternoon there will be short periods of rain, but not all the time."
        static let simpler = "It will rain a little, now and then, this afternoon."
    }

    // MARK: Limits

    /// Phrase mode (2 to 6 words, not ending in . ? !) shows the meaning card;
    /// sentence mode (7+ words, or . ? ! at the end) doesn't.
    static func wantsMeaningCard(_ text: String) -> Bool {
        let count = PhraseQuery.words(text).count
        return count >= 2 && !PhraseQuery.looksLikeSentence(text, wordCount: count)
    }

    /// Over 40 words or 300 characters: "Try a shorter sentence."
    static func isTooLong(sentence: String) -> Bool {
        sentence.count > maxSentenceCharacters || wordCount(sentence) > maxSentenceWords
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    // MARK: Prompts

    static func phrasePrompt(phrase: String, grounding: [GroundingWord]) -> String {
        (["Phrase: \"\(phrase)\""] + groundingLines(grounding)).joined(separator: "\n")
    }

    static func sentencePrompt(phrase: String, sentence: String, grounding: [GroundingWord]) -> String {
        (["Phrase: \"\(phrase)\"", "Sentence: \"\(sentence)\""] + groundingLines(grounding)).joined(separator: "\n")
    }

    private static func groundingLines(_ grounding: [GroundingWord]) -> [String] {
        guard !grounding.isEmpty else { return [] }
        return ["Word meanings from the dictionary (pick the one that fits):"]
            + grounding.prefix(maxGroundingWords).flatMap { word in
                word.meanings.map { "- \(word.word): \($0)" }
            }
    }

    // MARK: Grounding

    /// Senses sent per word when none has an example with the phrase.
    static let maxGroundingSenses = 3
    static let maxGlossCharacters = 140

    /// The senses to send for one word: only the sense with an example that
    /// contains the phrase (in any form), if there is one; otherwise the first
    /// three (Simple English senses come first in the dictionary), as short glosses.
    static func groundingMeanings(senses: [Sense], phrase: String,
                                  extraForms: [String: Set<String>] = [:]) -> [String] {
        if let fit = senses.first(where: { sense in
            sense.examples.contains { sentence($0, contains: phrase, extraForms: extraForms) }
        }) {
            return [shortGloss(fit.definition)]
        }
        return senses.prefix(maxGroundingSenses).map { shortGloss($0.definition) }
    }

    /// The first sentence of a definition, at most 140 characters (cut at a word).
    static func shortGloss(_ definition: String) -> String {
        var text = definition.trimmingCharacters(in: .whitespacesAndNewlines)
        if let end = text.range(of: ". ") {
            text = String(text[..<end.lowerBound]) + "."
        }
        guard text.count > maxGlossCharacters else { return text }
        let cut = text.prefix(maxGlossCharacters)
        let atWord = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return atWord.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
    }

    /// The second try, in the same session, when the first answer failed a check.
    static func retryPrompt(problems: [String]) -> String {
        "That answer breaks a rule: \(problems.joined(separator: "; ")). Write it again and follow every rule."
    }

    // MARK: Phrase in a sentence

    /// Whether the text has the phrase's words in a row, in any of their forms:
    /// case and punctuation are ignored; plurals and -s, -ed, -ing forms count, and
    /// so do the forms in `extraForms` (ran for run, from the dictionary).
    static func sentence(_ text: String, contains phrase: String, extraForms: [String: Set<String>] = [:]) -> Bool {
        let phraseWords = PhraseQuery.words(phrase)
        let wanted = PhraseQuery.matchTokens(phraseWords).map { word -> Set<String> in
            var allowed = variants(of: word)
            for form in extraForms[word] ?? [] { allowed.formUnion(variants(of: form)) }
            return allowed
        }
        let words = PhraseQuery.matchTokens(PhraseQuery.words(text))
        guard !wanted.isEmpty, words.count >= wanted.count else { return false }
        for start in 0...(words.count - wanted.count)
        where wanted.indices.allSatisfy({ wanted[$0].contains(words[start + $0]) }) {
            return true
        }
        return false
    }

    /// Regular inflections, both ways: shower -> showers, showered, showering;
    /// showers -> shower and its forms; running -> run.
    static func variants(of word: String) -> Set<String> {
        var stems: Set<String> = [word]
        for (suffix, replacement) in [("ies", "y"), ("ied", "y"), ("es", ""), ("s", ""), ("ed", ""),
                                      ("d", ""), ("ing", ""), ("ing", "e")]
        where word.hasSuffix(suffix) && word.count > suffix.count + 2 {
            stems.insert(String(word.dropLast(suffix.count)) + replacement)
        }
        // Doubled consonants: running -> run, stopped -> stop.
        for suffix in ["ing", "ed"] where word.hasSuffix(suffix) {
            let stem = String(word.dropLast(suffix.count))
            if stem.count >= 3, let last = stem.last, stem.dropLast().last == last, !"aeiou".contains(last) {
                stems.insert(String(stem.dropLast()))
            }
        }
        var out = stems
        for stem in stems {
            out.formUnion([stem + "s", stem + "es", stem + "ed", stem + "d", stem + "ing"])
            if stem.hasSuffix("e") { out.insert(String(stem.dropLast()) + "ing") }
            if stem.hasSuffix("y") {
                let base = String(stem.dropLast())
                out.formUnion([base + "ies", base + "ied"])
            }
            // run -> running, stop -> stopped
            if stem.count >= 3, let last = stem.last, !"aeiouwxy".contains(last),
               let before = stem.dropLast().last, "aeiou".contains(before) {
                out.formUnion([stem + String(last) + "ed", stem + String(last) + "ing"])
            }
        }
        return out
    }

    // MARK: Answer checks

    static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    static let months: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august",
                                      "september", "october", "november", "december"]
    /// Number words. Not "one": it is mostly a pronoun ("no one", "the one").
    static let numberWords: Set<String> = Set("""
        zero two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen \
        seventeen eighteen nineteen twenty thirty forty fifty sixty seventy eighty ninety hundred thousand \
        million billion
        """.split(separator: " ").map(String.init))

    /// What is wrong with one answer field, or [] when it passes: more than 30
    /// words; a number, weekday or month that is not in the input; the phrase
    /// itself, in any form. The texts are used in the retry prompt.
    static func problems(in answer: String, phrase: String, input: String,
                         extraForms: [String: Set<String>] = [:]) -> [String] {
        var out: [String] = []
        let count = wordCount(answer)
        if count > maxAnswerWords {
            out.append("it has \(count) words, but the most is \(maxAnswerWords)")
        }
        let inputWords = Set(PhraseQuery.words(input))
        for token in answer.split(whereSeparator: { !($0.isLetter || $0.isNumber) }) {
            let word = String(token)
            let lower = word.lowercased()
            guard !inputWords.contains(lower) else { continue }
            if word.contains(where: \.isNumber) || numberWords.contains(lower) {
                out.append("it adds the number \"\(word)\"")
            } else if weekdays.contains(lower) {
                out.append("it adds the day \"\(word)\"")
            } else if months.contains(lower), word.first?.isUppercase == true {
                // Capitalised only: "may" and "march" are also verbs.
                out.append("it adds the month \"\(word)\"")
            }
        }
        if sentence(answer, contains: phrase, extraForms: extraForms) {
            out.append("it uses the phrase \"\(phrase)\"")
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    // MARK: Cache key

    /// Lowercase, straight quotes, single spaces, no spaces at the ends.
    static func normalize(_ text: String) -> String {
        var s = text.lowercased()
        for (curly, straight) in [("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\"")] {
            s = s.replacingOccurrences(of: curly, with: straight)
        }
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// (normalized phrase, normalized sentence or empty, model version).
    static func cacheKey(phrase: String, sentence: String?, modelVersion: String) -> String {
        [normalize(phrase), normalize(sentence ?? ""), modelVersion].joined(separator: "\u{1F}")
    }
}
