import Testing
@testable import Gloss

/// "<phrase> is not in this sentence": lowercased, plurals and -s/-ed/-ing forms allowed.
struct PhraseInSentenceTests {
    @Test func findsThePhraseAsTyped() {
        #expect(ExplainRules.sentence("Expect occasional showers this afternoon.", contains: "occasional showers"))
    }

    @Test func findsShowersShowerAndShowered() {
        #expect(ExplainRules.sentence("There will be an occasional shower later.", contains: "occasional showers"))
        #expect(ExplainRules.sentence("Occasional showers are likely.", contains: "occasional shower"))
        #expect(ExplainRules.sentence("It occasional showered all week.", contains: "occasional showers"))
        #expect(ExplainRules.sentence("We showered after the game.", contains: "showers"))
        #expect(ExplainRules.sentence("She was showering.", contains: "shower"))
    }

    @Test func ignoresCaseAndPunctuation() {
        #expect(ExplainRules.sentence("EXPECT OCCASIONAL SHOWERS!", contains: "Occasional Showers"))
        #expect(ExplainRules.sentence("“Occasional, showers” they said.", contains: "occasional showers"))
    }

    @Test func missingPhrase() {
        #expect(!ExplainRules.sentence("The match went on despite the rain.", contains: "occasional showers"))
    }

    @Test func wordsMustBeInARow() {
        #expect(!ExplainRules.sentence("Showers here are occasional.", contains: "occasional showers"))
        #expect(!ExplainRules.sentence("An occasional heavy shower.", contains: "occasional shower"))
    }

    @Test func irregularFormsComeFromTheDictionary() {
        let forms: [String: Set<String>] = ["run": ["run", "ran", "running", "runs"]]
        #expect(ExplainRules.sentence("We ran out of milk.", contains: "run out of", extraForms: forms))
        #expect(!ExplainRules.sentence("We ran out of milk.", contains: "run out of"))
        #expect(ExplainRules.sentence("We are running out of milk.", contains: "run out of"))
    }
}

/// The checks before an answer is shown: length, a number/weekday/month not in
/// the input, the phrase repeated.
struct AnswerCheckTests {
    let phrase = "occasional showers"
    let input = "occasional showers Expect occasional showers this afternoon."

    @Test func goodAnswerPasses() {
        #expect(ExplainRules.problems(in: "It will rain a little, now and then, this afternoon.",
                                      phrase: phrase, input: input).isEmpty)
        #expect(ExplainRules.problems(in: "Short periods of rain that happen now and then, not all the time.",
                                      phrase: phrase, input: phrase).isEmpty)
    }

    @Test func tooLong() {
        let thirty = Array(repeating: "rain", count: 30).joined(separator: " ")
        let thirtyOne = thirty + " today"
        #expect(ExplainRules.problems(in: thirty, phrase: phrase, input: input).isEmpty)
        #expect(ExplainRules.problems(in: thirtyOne, phrase: phrase, input: input).count == 1)
    }

    @Test func weekdayNotInTheInput() {
        #expect(!ExplainRules.problems(in: "It will rain a little on Monday.", phrase: phrase, input: input).isEmpty)
        #expect(ExplainRules.problems(in: "It will rain a little on Monday.", phrase: phrase,
                                      input: input + " See you on Monday.").isEmpty)
    }

    @Test func numberOrMonthNotInTheInput() {
        #expect(!ExplainRules.problems(in: "It will rain 3 times.", phrase: phrase, input: input).isEmpty)
        #expect(!ExplainRules.problems(in: "It will rain two times.", phrase: phrase, input: input).isEmpty)
        #expect(!ExplainRules.problems(in: "It rains like this in April.", phrase: phrase, input: input).isEmpty)
        // "may" is also a verb: only the capitalised month counts.
        #expect(ExplainRules.problems(in: "It may rain a little.", phrase: phrase, input: input).isEmpty)
    }

    @Test func repeatsThePhrase() {
        #expect(!ExplainRules.problems(in: "Occasional showers are short rains.", phrase: phrase, input: input).isEmpty)
        #expect(!ExplainRules.problems(in: "An occasional shower is a light rain.", phrase: phrase, input: input).isEmpty)
    }
}

/// Cache keys: (normalized phrase, normalized sentence or empty, model version).
struct CacheKeyTests {
    let version = "Version 26.2 (Build 23C55) p1"

    @Test func caseAndExtraSpaces() {
        #expect(ExplainRules.cacheKey(phrase: "  Occasional   Showers ", sentence: nil, modelVersion: version)
                == ExplainRules.cacheKey(phrase: "occasional showers", sentence: nil, modelVersion: version))
        #expect(ExplainRules.cacheKey(phrase: "x y", sentence: "Expect  OCCASIONAL showers\n this afternoon.",
                                      modelVersion: version)
                == ExplainRules.cacheKey(phrase: "x y", sentence: "expect occasional showers this afternoon.",
                                         modelVersion: version))
    }

    @Test func curlyQuotes() {
        #expect(ExplainRules.cacheKey(phrase: "don\u{2019}t mind", sentence: "He said \u{201C}fine\u{201D}.",
                                      modelVersion: version)
                == ExplainRules.cacheKey(phrase: "don't mind", sentence: "He said \"fine\".", modelVersion: version))
    }

    @Test func sentenceAndModelVersionMatter() {
        let phraseOnly = ExplainRules.cacheKey(phrase: "run out of", sentence: nil, modelVersion: version)
        #expect(phraseOnly == ExplainRules.cacheKey(phrase: "run out of", sentence: "", modelVersion: version))
        #expect(phraseOnly != ExplainRules.cacheKey(phrase: "run out of", sentence: "We ran out of milk.",
                                                    modelVersion: version))
        #expect(phraseOnly != ExplainRules.cacheKey(phrase: "run out of", sentence: nil, modelVersion: "other p1"))
    }
}

/// When Search shows the meaning card, and when a sentence is too long.
struct LimitTests {
    @Test func meaningCardForTwoToSixWords() {
        #expect(!ExplainRules.wantsMeaningCard("showers"))
        #expect(ExplainRules.wantsMeaningCard("occasional showers"))
        #expect(ExplainRules.wantsMeaningCard("once in a blue moon"))
        #expect(!ExplainRules.wantsMeaningCard("one two three four five six seven"))
        #expect(!ExplainRules.wantsMeaningCard("Expect occasional showers."))
    }

    @Test func sentenceLimits() {
        #expect(!ExplainRules.isTooLong(sentence: "Expect occasional showers this afternoon."))
        #expect(ExplainRules.isTooLong(sentence: Array(repeating: "rain", count: 41).joined(separator: " ")))
        #expect(ExplainRules.isTooLong(sentence: String(repeating: "a", count: 301)))
    }
}
