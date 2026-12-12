import SwiftData
import SwiftUI

/// The search tab. On iPhone the field sits at the bottom (iOS 26, `.searchable`
/// on the TabView); on iPad it sits at the top of the screen. Results update on
/// every keystroke and every row already shows its meaning. Two to six words get
/// a meaning card on top: the dictionary's when the phrase is an entry, else
/// Apple Intelligence's (on device).
struct SearchView: View {
    @Environment(\.dictionary) private var dictionary
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(ExplainService.self) private var explain
    @Query(sort: \RecentSearch.date, order: .reverse) private var recentSearches: [RecentSearch]
    @Query private var savedWords: [SavedWord]
    @Query private var savedPhrases: [SavedPhrase]
    /// The search text (shared with the tab bar's field on iPhone).
    @Binding var query: String
    /// iPad: show our own search field at the top of the screen.
    var showsField = false
    /// Increases when ⌘F or the search circle asks for the cursor.
    var focusRequest = 0
    @FocusState private var fieldFocused: Bool
    @State private var hits: [SearchHit] = []
    @State private var topExample: String?
    @State private var suggestions: [EntrySummary] = []
    /// Two or more words: phrases, examples and word by word.
    @State private var phrase: PhraseResults?
    /// The meaning card above the phrase results (nil: no card).
    @State private var meaning: MeaningCardState?
    /// The phrase the card is about (lowercase words, or the entry's headword).
    @State private var cardPhrase = ""
    @State private var meaningTask: Task<Void, Never>?
    /// iPad: "In a sentence" as a sheet.
    @State private var contextSheet: ContextRequest?
    @State private var path: [Route] = []

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var isPhraseQuery: Bool { PhraseQuery.isPhrase(trimmed) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle("Search")
                        .padding(.top, 8)
                    if showsField {
                        GlossSearchField(text: $query, focused: $fieldFocused, onSubmit: openTopHit)
                            .padding(.top, 14)
                    }
                    if trimmed.isEmpty {
                        emptyState
                    } else if isPhraseQuery {
                        if let phrase { phraseResults(phrase) }
                    } else if let top = hits.first {
                        results(top: top)
                    } else {
                        noMatches
                    }
                }
                .padding(.horizontal, isPad ? Theme.padMargin : Theme.margin)
                .padding(.bottom, 32)
                .frame(maxWidth: isPad ? .infinity : 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(GlossBackground())
            .toolbar(.hidden, for: .navigationBar)
            .glossDestinations()
        }
        .inSentenceSheet($contextSheet)
        // Return opens the top hit.
        .onSubmit(of: .search) { openTopHit() }
        .onChange(of: query, initial: true) { old, new in
            // Warm the model up as soon as the query becomes a phrase.
            if !old.contains(" ") && new.contains(" ") { explain.prewarm() }
            runSearch()
        }
        .onChange(of: focusRequest) { _, _ in fieldFocused = true }
        .task {
            // `-screen context`: open "In a sentence" with the sample sentence.
            if LaunchOptions.current.screen == .context && path.isEmpty && contextSheet == nil {
                openContext(phrase: LaunchOptions.samplePhrase, sentence: LaunchOptions.sampleSentence,
                            explainOnAppear: true)
            }
        }
    }

    private var isPad: Bool { sizeClass == .regular }
    /// iPad results in two columns, except at accessibility text sizes (too narrow).
    private var usesColumns: Bool { isPad && !typeSize.isAccessibilitySize }

    // MARK: States

    @ViewBuilder
    private var emptyState: some View {
        Text("Start typing. The meaning shows up next to every word, so you rarely need to tap.")
            .glossFont(.body)
            .foregroundStyle(Theme.secondaryLabel)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 12)
        if !recentSearches.isEmpty {
            ListCaption(text: "Recent searches")
                .padding(.top, 28)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(recentSearches.prefix(12)) { recent in
                    RecentChip(text: recent.query) { query = recent.query }
                }
            }
            .padding(.top, 10)
        }
    }

    @ViewBuilder
    private func results(top: SearchHit) -> some View {
        let more = Array(hits.dropFirst())
        if usesColumns {
            // iPad: the top hit on the left, more words on the right.
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    ListCaption(text: "Top hit")
                    TopHitCard(hit: top, query: trimmed, example: topExample) { open(top.entry.word) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 8) {
                    if !more.isEmpty {
                        ListCaption(text: "More words")
                        moreWords(more)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.top, 20)
        } else {
            ListCaption(text: "Top hit")
                .padding(.top, 20)
            TopHitCard(hit: top, query: trimmed, example: topExample) { open(top.entry.word) }
                .padding(.top, 8)
            if !more.isEmpty {
                ListCaption(text: "More words")
                    .padding(.top, 24)
                moreWords(more)
                    .padding(.top, 8)
            }
        }
    }

    private func moreWords(_ more: [SearchHit]) -> some View {
        GroupedCard(items: more) { hit in
            Button { open(hit.entry.word) } label: {
                SearchRow(hit: hit, query: trimmed)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var noMatches: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No words start with “\(trimmed)”")
                .glossFont(.rowTitle)
                .foregroundStyle(Theme.label)
            Text(suggestions.isEmpty ? "Check the spelling, or try fewer letters." : "Did you mean one of these?")
                .glossFont(.callout)
                .foregroundStyle(Theme.secondaryLabel)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .padding(.top, 28)
        if !suggestions.isEmpty {
            GroupedCard(items: suggestions) { entry in
                Button { open(entry.word) } label: {
                    WordRow(word: entry.word, meaning: entry.shortDef.asListMeaning)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 12)
        }
    }

    // MARK: Phrases

    /// The meaning card, then a. Phrases, b. Found in examples, c. Word by word (or
    /// the hard words of a sentence). iPad: the card, a and b on the left, c on the right.
    @ViewBuilder
    private func phraseResults(_ results: PhraseResults) -> some View {
        let hasLeft = meaning != nil || !listedPhrases(results).isEmpty || !results.examples.isEmpty
        if results.isEmpty && !results.isSentence && meaning == nil {
            Text("Gloss has no phrase, example or word that matches. Check the spelling of each word.")
                .glossFont(.body)
                .foregroundStyle(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        } else if usesColumns && hasLeft {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    meaningSection
                    phraseAndExampleSections(results)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 0) {
                    wordSection(results)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            meaningSection
            phraseAndExampleSections(results)
            wordSection(results)
        }
    }

    @ViewBuilder
    private var meaningSection: some View {
        switch meaning {
        case nil:
            EmptyView()
        case .unavailable?:
            Text("Whole-phrase meanings need Apple Intelligence.")
                .glossFont(.callout)
                .foregroundStyle(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        case let state?:
            PhraseMeaningCard(phrase: cardPhrase, state: state, isSaved: isCardSaved(state),
                              canAddSentence: explain.isAvailable,
                              onAddSentence: { openContext(phrase: cardPhrase) },
                              onSave: { toggleCardSaved(state) },
                              onOpenEntry: { if case .dictionary(let entry) = state { open(entry.word) } })
                .padding(.top, 16)
        }
    }

    /// Phrase headwords, without the one the dictionary card already shows.
    private func listedPhrases(_ results: PhraseResults) -> [EntrySummary] {
        guard case .dictionary(let shown)? = meaning else { return results.phrases }
        return results.phrases.filter { $0.id != shown.id }
    }

    @ViewBuilder
    private func phraseAndExampleSections(_ results: PhraseResults) -> some View {
        let phrases = listedPhrases(results)
        if !phrases.isEmpty {
            ListCaption(text: "Phrases")
                .padding(.top, meaning == nil ? 20 : 24)
            GroupedCard(items: phrases) { entry in
                Button { open(entry.word) } label: {
                    WordRow(word: entry.word, meaning: entry.shortDef.asListMeaning)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
        if !results.examples.isEmpty {
            ListCaption(text: "Found in examples")
                .padding(.top, meaning == nil ? 20 : 24)
            GroupedCard(items: results.examples) { hit in
                Button { open(hit.entry.word) } label: {
                    ExampleHitRow(hit: hit, spellings: results.spellings)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private func wordSection(_ results: PhraseResults) -> some View {
        ListCaption(text: results.isSentence ? "Hard words in this sentence" : "Word by word")
            .padding(.top, meaning == nil || usesColumns ? 20 : 24)
        if results.words.isEmpty {
            Text(results.isSentence ? "None. Every word here is a common one." : "No words found.")
                .glossFont(.callout)
                .foregroundStyle(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        } else {
            GroupedCard(items: results.words) { entry in
                Button { open(entry.word) } label: {
                    PhraseWordRow(entry: entry)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
    }

    // MARK: Actions

    private func runSearch() {
        let q = trimmed
        meaningTask?.cancel()
        meaningTask = nil
        guard !q.isEmpty else {
            hits = []
            suggestions = []
            topExample = nil
            phrase = nil
            meaning = nil
            return
        }
        if PhraseQuery.isPhrase(q) {
            // Several queries: run them off the main thread, and keep the last
            // results on screen until the new ones are ready.
            hits = []
            suggestions = []
            topExample = nil
            let store = dictionary
            let wantsCard = ExplainRules.wantsMeaningCard(q)
            Task {
                let found = await Task.detached { store.phraseSearch(q) }.value
                guard trimmed == q else { return }
                phrase = found
                if wantsCard, let found, !found.isEmpty {
                    updateMeaning(for: q, results: found)
                } else {
                    meaning = nil
                    if found?.isEmpty == false { ReadyMarker.signal(.search) }
                }
            }
            return
        }
        phrase = nil
        meaning = nil
        hits = dictionary.search(q)
        topExample = hits.first.flatMap { dictionary.firstExample(id: $0.entry.id) }
        if !hits.isEmpty { ReadyMarker.signal(.search) }
        if hits.isEmpty {
            let store = dictionary
            Task {
                let found = await Task.detached { store.suggestions(for: q) }.value
                if trimmed == q { suggestions = found }
            }
        } else {
            suggestions = []
        }
    }

    /// Dictionary first: a phrase that is an entry shows its definition and never
    /// calls the model. Otherwise a saved answer shows at once, or the model writes
    /// one once typing pauses (the rest of the results don't wait for it).
    private func updateMeaning(for q: String, results: PhraseResults) {
        if let entry = results.exact {
            cardPhrase = entry.word
            meaning = .dictionary(entry)
            explain.noteDictionary(phrase: entry.word, definition: entry.shortDef)
            ReadyMarker.signal(.search)
            return
        }
        let key = PhraseQuery.words(q).joined(separator: " ")
        cardPhrase = key
        guard explain.isAvailable else {
            meaning = .unavailable
            ReadyMarker.signal(.search)
            return
        }
        if let saved = explain.cachedMeaning(key, in: context) {
            meaning = .written(saved)
            ReadyMarker.signal(.search)
            return
        }
        meaning = .loading
        let store = dictionary
        let service = explain
        let modelContext = context
        meaningTask = Task {
            // Wait until typing pauses, so half-typed words don't go to the model.
            if !LaunchOptions.current.usesSampleData {
                try? await Task.sleep(for: .milliseconds(650))
            }
            guard !Task.isCancelled else { return }
            let help = await Task.detached { store.phraseHelp(key) }.value
            guard !Task.isCancelled else { return }
            let written = await service.phraseMeaning(key, help: help, in: modelContext)
            guard !Task.isCancelled, trimmed == q else { return }
            if let written {
                meaning = .written(written)
            } else {
                meaning = .unavailable
            }
            ReadyMarker.signal(.search)
        }
    }

    private func isCardSaved(_ state: MeaningCardState) -> Bool {
        if case .dictionary(let entry) = state {
            return savedWords.contains { $0.word == entry.word }
        }
        return savedPhrases.contains { $0.phrase == cardPhrase }
    }

    /// A dictionary phrase goes into the Word Book like any word (and gets
    /// reviewed); a written meaning is saved as a phrase.
    private func toggleCardSaved(_ state: MeaningCardState) {
        switch state {
        case .dictionary(let entry):
            if let existing = savedWords.first(where: { $0.word == entry.word }) {
                context.delete(existing)
            } else {
                context.insert(SavedWord(word: entry.word))
            }
        case .written(let text):
            if let existing = savedPhrases.first(where: { $0.phrase == cardPhrase }) {
                context.delete(existing)
            } else {
                context.insert(SavedPhrase(phrase: cardPhrase, meaning: text))
            }
        case .loading, .unavailable:
            return
        }
        try? context.save()
    }

    /// "In a sentence": pushed on iPhone, a sheet on iPad.
    private func openContext(phrase: String, sentence: String = "", explainOnAppear: Bool = false) {
        if isPad {
            contextSheet = ContextRequest(phrase: phrase, sentence: sentence, explainOnAppear: explainOnAppear)
        } else {
            path.append(.context(phrase: phrase, sentence: sentence, explainOnAppear: explainOnAppear))
        }
    }

    private func openTopHit() {
        if isPhraseQuery, let phrase {
            let first = phrase.phrases.first ?? phrase.examples.first?.entry ?? phrase.words.first
            if let first { open(first.word) }
        } else if let top = hits.first {
            open(top.entry.word)
        }
    }

    private func open(_ word: String) {
        if !LaunchOptions.current.usesSampleData {
            UserStore.recordSearch(trimmed.isEmpty ? word : trimmed, in: context)
        }
        path.append(.word(word))
    }
}

/// The bigger first result, with a play button and an example.
struct TopHitCard: View {
    let hit: SearchHit
    let query: String
    var example: String?
    let open: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var isNocturne: Bool { colorScheme == .dark }

    /// Grey card; in Nocturne a violet inner border and a glow in the top-right corner.
    private var cardSurface: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        // The glow is an overlay so it never changes the card's size.
        return shape.fill(Theme.card)
            .overlay(alignment: .topTrailing) {
                if isNocturne {
                    Circle()
                        .fill(RadialGradient(colors: [Theme.glow, Theme.glow.opacity(0)], center: .center,
                                             startRadius: 0, endRadius: 120))
                        .frame(width: 240, height: 240)
                        .offset(x: 80, y: -90)
                }
            }
            .clipShape(shape)
        .overlay(shape.strokeBorder(isNocturne ? Theme.violetLine : .clear, lineWidth: 1))
        .shadow(color: isNocturne ? .black.opacity(0.45) : .clear, radius: 20, y: 16)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    PrefixText(word: hit.entry.word, prefix: hit.matchedForm == nil ? query : "")
                        .glossFont(.topHit)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Button {
                        Speaker.shared.speak(hit.entry.word)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(isNocturne ? Theme.onAccent : Theme.accent)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(isNocturne ? Theme.accent : Theme.softAccent))
                            .shadow(color: isNocturne ? Theme.glow : .clear, radius: 9)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play pronunciation")
                }
                Text(hit.matchedForm.map { "\(hit.entry.pos) · form “\($0)”" } ?? hit.entry.pos)
                    .glossFont(.caption)
                    .foregroundStyle(Theme.secondaryLabel)
                    .padding(.top, 2)
                Text(hit.entry.shortDef)
                    .glossFont(.rowTitle)
                    .foregroundStyle(Theme.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                if let example {
                    Text(example)
                        .glossFont(.callout)
                        .foregroundStyle(Theme.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { cardSurface }
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
            .onTapGesture(perform: open)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
    }
}

/// A "More words" row: word with the typed prefix in black, part of speech,
/// and the meaning on one line.
struct SearchRow: View {
    let hit: SearchHit
    let query: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    PrefixText(word: hit.entry.word, prefix: hit.matchedForm == nil ? query : "")
                        .glossFont(.rowTitle)
                    Text(hit.entry.pos)
                        .glossFont(.caption)
                        .foregroundStyle(Theme.secondaryLabel)
                }
                Text(hit.entry.shortDef)
                    .glossFont(.rowSubtitle)
                    .foregroundStyle(Theme.secondaryLabel)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Chevron()
        }
        .padding(.vertical, 12)
        .padding(.trailing, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A "Found in examples" row: the sentence with the phrase in bold, then
/// "from shower ›". Tapping opens that headword.
struct ExampleHitRow: View {
    let hit: ExampleHit
    /// The spellings searched for each word, to find the phrase in the sentence.
    var spellings: [[String]] = []

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sentence)
                .glossFont(.example)
                .foregroundStyle(Theme.chipLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text(source)
                .glossFont(.caption)
                .foregroundStyle(Theme.secondaryLabel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .padding(.trailing, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(hit.text) From \(hit.entry.word).")
    }

    private var sentence: AttributedString {
        var text = AttributedString(hit.text)
        if let range = Self.phraseRange(in: hit.text, spellings: spellings),
           let attributed = Range(range, in: text) {
            text[attributed].inlinePresentationIntent = .stronglyEmphasized
            text[attributed].foregroundColor = colorScheme == .dark ? Theme.accent : Theme.label
        }
        return text
    }

    private var source: AttributedString {
        var word = AttributedString(hit.entry.word)
        word.inlinePresentationIntent = .stronglyEmphasized
        word.foregroundColor = Theme.label
        return AttributedString("from ") + word + AttributedString(" ›")
    }

    /// Where the phrase's words stand in a row in the sentence, in any searched spelling.
    static func phraseRange(in text: String, spellings: [[String]]) -> Range<String.Index>? {
        guard !spellings.isEmpty else { return nil }
        var words: [(word: String, range: Range<String.Index>)] = []
        var start: String.Index?
        var index = text.startIndex
        while index <= text.endIndex {
            let isWordCharacter = index < text.endIndex
                && (text[index].isLetter || text[index].isNumber || text[index] == "'" || text[index] == "\u{2019}")
            if isWordCharacter {
                if start == nil { start = index }
            } else if let s = start {
                let word = text[s..<index].lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
                words.append((word, s..<index))
                start = nil
            }
            if index == text.endIndex { break }
            index = text.index(after: index)
        }
        guard words.count >= spellings.count else { return nil }
        for first in 0...(words.count - spellings.count)
        where spellings.indices.allSatisfy({ spellings[$0].contains(words[first + $0].word) }) {
            return words[first].range.lowerBound..<words[first + spellings.count - 1].range.upperBound
        }
        return nil
    }
}

/// A "Word by word" row: the word and its part of speech, then its meaning on one line.
struct PhraseWordRow: View {
    let entry: EntrySummary

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.word)
                        .glossFont(.rowTitle)
                        .foregroundStyle(Theme.label)
                    Text(entry.pos)
                        .glossFont(.caption, weight: .medium)
                        .foregroundStyle(Theme.secondaryLabel)
                }
                Text(entry.shortDef.asListMeaning)
                    .glossFont(.rowSubtitle)
                    .foregroundStyle(Theme.secondaryLabel)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Chevron()
        }
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The typed prefix in the label colour, the rest of the word in grey.
struct PrefixText: View {
    let word: String
    let prefix: String

    var body: some View {
        Text(attributed)
            .accessibilityLabel(word)
    }

    private var attributed: AttributedString {
        var text = AttributedString(word)
        text.foregroundColor = Theme.label
        let p = prefix.trimmingCharacters(in: .whitespaces)
        guard !p.isEmpty, word.lowercased().hasPrefix(p.lowercased()) else { return text }
        let start = text.characters.index(text.startIndex, offsetBy: p.count)
        text[start..<text.endIndex].foregroundColor = Theme.secondaryLabel
        return text
    }
}

/// iPad search field, at the top of the Search screen.
struct GlossSearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.secondaryLabel)
                .accessibilityHidden(true)
            TextField("Any English word", text: $text)
                .glossFont(.body)
                .foregroundStyle(Theme.label)
                .focused(focused)
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.secondaryLabel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.cardBorder, lineWidth: 1))
        .contentShape(Capsule())
        .onTapGesture { focused.wrappedValue = true }
    }
}
