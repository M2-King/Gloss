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

/// Grounding: the sense whose example has the phrase, else the first three senses.
struct GroundingTests {
    /// "shower" as in gloss.sqlite: the rain sense is the second one.
    let shower = [
        Sense(id: 0, pos: "noun", definition: "A shower is a place with water spraying down to clean something.",
              examples: ["I got up, went to the toilet, and jumped in the shower."], domain: nil, register: nil),
        Sense(id: 1, pos: "noun", definition: "A shower is a light rain.",
              examples: ["Today, it will be cloudy with occasional showers."], domain: nil, register: nil),
        Sense(id: 2, pos: "verb", definition: "If you shower, you spray water on your body to clean yourself.",
              examples: ["After his workout, he showered quickly and then got dressed."], domain: nil, register: nil),
    ]

    @Test func occasionalShowersGivesShowerTheRainSense() {
        #expect(ExplainRules.groundingMeanings(senses: shower, phrase: "occasional showers")
                == ["A shower is a light rain."])
    }

    @Test func noExampleWithThePhraseGivesTheFirstThree() {
        let fence = [
            Sense(id: 0, pos: "noun", definition: "A fence is like a thin wall that is not part of a building. It stops people.",
                  examples: ["We put up a tall fence around the yard."], domain: nil, register: nil),
            Sense(id: 1, pos: "noun", definition: "A fence is a person who buys things from people who stole them.",
                  examples: [], domain: nil, register: nil),
            Sense(id: 2, pos: "verb", definition: "When someone fences a piece of land, they put up a fence around it.",
                  examples: [], domain: nil, register: nil),
            Sense(id: 3, pos: "verb", definition: "When someone fences, they fight with swords as a sport.",
                  examples: [], domain: nil, register: nil),
        ]
        let meanings = ExplainRules.groundingMeanings(senses: fence, phrase: "on the fence")
        #expect(meanings.count == 3)
        // Short glosses: the first sentence only.
        #expect(meanings.first == "A fence is like a thin wall that is not part of a building.")
    }

    @Test func longGlossesAreCut() {
        let gloss = ExplainRules.shortGloss(String(repeating: "word ", count: 60))
        #expect(gloss.count <= ExplainRules.maxGlossCharacters + 1)
        #expect(gloss.hasSuffix("…"))
    }
}

/// Phrase mode vs sentence mode: 7+ words or . ? ! at the end is a sentence.
struct PhraseOrSentenceTests {
    @Test func upToSixWordsIsAPhrase() {
        #expect(!PhraseQuery.looksLikeSentence("once in a blue moon", wordCount: 5))
        #expect(!PhraseQuery.looksLikeSentence("let the cat out of bag", wordCount: 6))
        #expect(ExplainRules.wantsMeaningCard("let the cat out of bag"))
    }

    @Test func sevenWordsOrEndPunctuationIsASentence() {
        #expect(PhraseQuery.looksLikeSentence("let the cat out of the bag", wordCount: 7))
        #expect(PhraseQuery.looksLikeSentence("We ran out of milk.", wordCount: 5))
        #expect(PhraseQuery.looksLikeSentence("Is it raining?", wordCount: 3))
        #expect(!ExplainRules.wantsMeaningCard("let the cat out of the bag"))
        #expect(!ExplainRules.wantsMeaningCard("We ran out of milk."))
    }
}
