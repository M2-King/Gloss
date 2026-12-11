import Foundation

nonisolated enum FrequencyBand: Int, Sendable, Hashable {
    case common = 0, lessCommon = 1, rare = 2

    var title: String {
        switch self {
        case .common: "Common"
        case .lessCommon: "Less common"
        case .rare: "Rare"
        }
    }
}

/// The parts of an entry that lists and cards need.
nonisolated struct EntrySummary: Identifiable, Hashable, Sendable {
    let id: Int64
    let word: String
    let zipf: Double
    let band: FrequencyBand
    let pos: String
    let shortDef: String
    let ipaUK: String?
    let ipaUS: String?
    /// Written syllables ("e", "phem", "er", "al") and the stressed one, when known.
    let syllables: [String]
    let stress: Int?
    let register: String?

    var hasStress: Bool { stress != nil && !syllables.isEmpty }
    /// Any pronunciation, UK first.
    var ipa: String? { ipaUK ?? ipaUS }
}

nonisolated struct Sense: Identifiable, Hashable, Sendable {
    let id: Int          // order within the entry
    let pos: String
    let definition: String
    let examples: [String]
    let domain: String?
    let register: String?
}

nonisolated struct RelatedWord: Identifiable, Hashable, Sendable {
    var id: String { word }
    let word: String
    /// The headword it links to, if the dictionary has one.
    let targetID: Int64?
    /// "Similar, but different" note (optional table), else nil.
    let note: String?
    /// The related word's own one-line meaning.
    let meaning: String?
}

nonisolated struct OriginStep: Hashable, Sendable {
    let language: String
    let text: String
}

nonisolated struct Entry: Identifiable, Hashable, Sendable {
    let summary: EntrySummary
    let senses: [Sense]
    let synonyms: [RelatedWord]
    let antonyms: [RelatedWord]
    let collocations: [String]
    let origin: [OriginStep]
    /// Lower-case inflected forms ("ran", "running"), used to bold the word in examples.
    let forms: [String]

    var id: Int64 { summary.id }
    var word: String { summary.word }
    var firstExample: String? { senses.lazy.compactMap(\.examples.first).first }

    /// "Similar, but different" only when there are notes on how the words
    /// differ; otherwise each row just shows the synonym's own meaning.
    var similarTitle: String {
        synonyms.contains { $0.note != nil } ? "Similar, but different" : "Similar words"
    }
}

nonisolated struct SearchHit: Identifiable, Hashable, Sendable {
    let entry: EntrySummary
    /// Set when the query matched an inflected form ("ran" -> run).
    let matchedForm: String?
    var id: Int64 { entry.id }
}

/// What a word in a definition or example links to (tap-to-look-up).
nonisolated struct TokenLink: Hashable, Sendable {
    let entryID: Int64
    let word: String
    let band: FrequencyBand
}
