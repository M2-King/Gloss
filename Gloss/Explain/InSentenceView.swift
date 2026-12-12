import SwiftData
import SwiftUI

/// "In a sentence": the user pastes the sentence where they met the phrase, and
/// Apple Intelligence says what the phrase means there and says the whole
/// sentence more simply. iPhone: a pushed page. iPad: a centred sheet.
struct InSentenceView: View {
    let phrase: String
    var initialSentence = ""
    /// Explain at once (the screenshot job's `-screen context`).
    var explainOnAppear = false
    /// iPad sheet: a Close button instead of Back.
    var isSheet = false

    @Environment(\.dictionary) private var dictionary
    @Environment(\.modelContext) private var context
    @Environment(ExplainService.self) private var explain
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Query private var savedMatches: [SavedPhrase]

    private enum Phase: Equatable {
        case idle, working, done, failed, tooLong
    }

    @State private var sentence = ""
    @State private var help = PhraseHelp()
    @State private var result: SentenceAnswer?
    @State private var phase: Phase = .idle
    /// The sentence the result (or the "not in this sentence" line) is for.
    @State private var explainedSentence = ""
    @State private var loaded = false
    @State private var next: String?
    @FocusState private var fieldFocused: Bool

    init(phrase: String, initialSentence: String = "", explainOnAppear: Bool = false, isSheet: Bool = false) {
        self.phrase = phrase
        self.initialSentence = initialSentence
        self.explainOnAppear = explainOnAppear
        self.isSheet = isSheet
        _savedMatches = Query(filter: #Predicate<SavedPhrase> { $0.phrase == phrase })
    }

    private var isNocturne: Bool { colorScheme == .dark }
    private var trimmedSentence: String { sentence.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isSaved: Bool {
        guard result != nil, let saved = savedMatches.first else { return false }
        return saved.sentence == explainedSentence
    }
    /// After Explain: the sentence doesn't have the phrase (in any form).
    private var phraseMissing: Bool {
        !explainedSentence.isEmpty && phase != .tooLong
            && !ExplainRules.sentence(explainedSentence, contains: phrase, extraForms: help.forms)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("In a sentence")
                    .glossFont(.largeTitle)
                    .foregroundStyle(Theme.label)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 6)
                ListCaption(text: "Your sentence")
                    .padding(.top, 16)
                inputCard
                    .padding(.top, 8)
                if phase == .tooLong {
                    note("Try a shorter sentence.")
                } else if phraseMissing {
                    note("“\(phrase)” is not in this sentence. Gloss will still try, but check the result.")
                }
                resultSection
                if !help.words.isEmpty {
                    ListCaption(text: "The words")
                        .padding(.top, 20)
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(help.words) { word in
                            WordChip(word: word.word, pos: word.pos) { next = word.word }
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .readableWidth()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(GlossBackground(glowTop: -330))
        .safeAreaInset(edge: .bottom) {
            GlassBarButton(title: isSaved ? "Saved to Word Book" : "Save to Word Book", isOn: isSaved) {
                toggleSaved()
            }
            .disabled(result == nil)
            .opacity(result == nil ? 0.5 : 1)
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
            .readableWidth(560)
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $next) { WordView(word: $0) }
        // As on the word page, the Save button takes the tab bar's place.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(Theme.label)
                    .accessibilityLabel("Close")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                PhraseChip(phrase: phrase)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .task { await load() }
    }

    // MARK: Parts

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Paste or type the sentence where you saw it", text: $sentence, axis: .vertical)
                .lineLimit(2...4)
                .glossFont(.body)
                .foregroundStyle(Theme.label)
                .focused($fieldFocused)
                .accessibilityLabel("Your sentence")
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button {
                    sentence = ""
                    explainedSentence = ""
                    result = nil
                    phase = .idle
                    fieldFocused = true
                } label: {
                    Text("Clear")
                        .glossFont(.callout, weight: .semibold)
                        .foregroundStyle(Theme.label)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(isNocturne ? Color.white.opacity(0.06) : Color(UIColor(hex: 0xE3E3E8))))
                        .overlay(Capsule().strokeBorder(isNocturne ? Color.white.opacity(0.12) : .clear, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(sentence.isEmpty)
                Button {
                    Task { await runExplain() }
                } label: {
                    Text("Explain")
                        .glossFont(.callout, weight: .semibold)
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(Theme.accent))
                        .shadow(color: isNocturne ? Theme.glow : .clear, radius: 9)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(trimmedSentence.isEmpty || phase == .working)
                .opacity(trimmedSentence.isEmpty ? 0.5 : 1)
                .accessibilityHint("Explains the phrase in your sentence")
            }
        }
        .padding(.top, 14)
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .padding(.bottom, 12)
        .cardBackground()
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .glossFont(.callout)
            .foregroundStyle(Theme.secondaryLabel)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            .padding(.top, 10)
    }

    @ViewBuilder
    private var resultSection: some View {
        switch phase {
        case .working:
            resultCard(nil)
                .padding(.top, 20)
        case .done:
            if let result {
                resultCard(result)
                    .padding(.top, 20)
            }
        case .failed:
            note("Whole-phrase meanings need Apple Intelligence.")
                .padding(.top, 10)
        case .idle, .tooLong:
            EmptyView()
        }
    }

    /// The hero card: IN THIS SENTENCE, a divider, SAID MORE SIMPLY, the footnote.
    /// Nil shows the shimmer while the model writes.
    private func resultCard(_ answer: SentenceAnswer?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            capsLabel("IN THIS SENTENCE")
            Group {
                if let answer {
                    Text(answer.inThisSentence)
                        .glossFont(.heroMeaning)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ShimmerLines(color: shimmerColor)
                }
            }
            .padding(.top, 10)
            Rectangle()
                .fill(isNocturne ? Color.white.opacity(0.08) : Color.white.opacity(0.18))
                .frame(height: 1)
                .padding(.vertical, 16)
                .accessibilityHidden(true)
            capsLabel("SAID MORE SIMPLY")
            Group {
                if let answer {
                    Text(answer.simpler)
                        .glossFont(.body)
                        .foregroundStyle(isNocturne ? Theme.label : .white)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ShimmerLines(color: shimmerColor)
                }
            }
            .padding(.top, 8)
            Text("Apple Intelligence, on this \(ThisDevice.name) · can be wrong")
                .glossFont(.caption)
                .foregroundStyle(isNocturne ? Theme.secondaryLabel : .white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
        .padding(.vertical, 20)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroCardBackground(ringOffset: CGSize(width: 80, height: -80), ringsInNocturne: false))
        .accessibilityElement(children: .combine)
    }

    private var shimmerColor: Color { isNocturne ? .white.opacity(0.10) : .white.opacity(0.22) }

    private func capsLabel(_ text: String) -> some View {
        Text(text)
            .glossFont(.capsLabel)
            .foregroundStyle(isNocturne ? Theme.accent : .white.opacity(0.88))
    }

    // MARK: Actions

    private func load() async {
        guard !loaded else { return }
        loaded = true
        if sentence.isEmpty { sentence = initialSentence }
        let store = dictionary
        let words = phrase
        help = await Task.detached { store.phraseHelp(words) }.value
        let text = initialSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // Opened from Saved: show what was saved; no model needed.
        if let saved = savedMatches.first, saved.sentence == text, !saved.inThisSentence.isEmpty {
            result = SentenceAnswer(inThisSentence: saved.inThisSentence, simpler: saved.simpler)
            explainedSentence = text
            phase = .done
        } else if let cached = explain.cachedSentence(phrase: phrase, sentence: text, in: context) {
            result = cached
            explainedSentence = text
            phase = .done
        } else if explainOnAppear {
            await runExplain()
        }
    }

    private func runExplain() async {
        let text = trimmedSentence
        guard !text.isEmpty else { return }
        fieldFocused = false
        explainedSentence = text
        result = nil
        if ExplainRules.isTooLong(sentence: text) {
            phase = .tooLong
            return
        }
        phase = .working
        let answer = await explain.sentenceMeaning(phrase: phrase, sentence: text, help: help, in: context)
        guard explainedSentence == text else { return }
        result = answer
        phase = answer == nil ? .failed : .done
        ReadyMarker.signal(.context)
    }

    /// Saves the phrase with this sentence and both meanings (replacing an
    /// earlier sentence), or removes it.
    private func toggleSaved() {
        guard let result else { return }
        if isSaved, let saved = savedMatches.first {
            context.delete(saved)
        } else if let saved = savedMatches.first {
            saved.sentence = explainedSentence
            saved.inThisSentence = result.inThisSentence
            saved.simpler = result.simpler
            saved.added = .now
        } else {
            let meaning = explain.cachedMeaning(phrase, in: context) ?? ""
            context.insert(SavedPhrase(phrase: phrase, meaning: meaning, sentence: explainedSentence,
                                       inThisSentence: result.inThisSentence, simpler: result.simpler))
        }
        try? context.save()
    }
}

/// The phrase at the top right of "In a sentence": an outlined chip
/// (Nocturne: violet tint and line).
struct PhraseChip: View {
    let phrase: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isNocturne = colorScheme == .dark
        Text(phrase)
            .glossFont(.callout, weight: .semibold)
            .foregroundStyle(Theme.label)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .frame(maxWidth: 240)
            .fixedSize(horizontal: true, vertical: false)
            .background(Capsule().fill(isNocturne ? Theme.softAccent : .clear))
            .overlay(Capsule().strokeBorder(isNocturne ? Theme.violetLine : Theme.label,
                                            lineWidth: isNocturne ? 1 : 1.5))
            .accessibilityLabel("Phrase: \(phrase)")
    }
}

/// A word with its short part of speech ("occasional adj"); opens the word.
struct WordChip: View {
    let word: String
    let pos: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(word)
                    .glossFont(.callout, weight: .semibold)
                    .foregroundStyle(Theme.label)
                Text(Self.short(pos))
                    .glossFont(.callout, weight: .medium)
                    .foregroundStyle(Theme.secondaryLabel)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Capsule().fill(Theme.card))
            .overlay(Capsule().strokeBorder(colorScheme == .dark ? Color.white.opacity(0.10) : .clear, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this word")
    }

    static func short(_ pos: String) -> String {
        switch pos {
        case "adjective": "adj"
        case "adverb": "adv"
        case "preposition": "prep"
        case "pronoun": "pron"
        case "conjunction": "conj"
        case "interjection": "interj"
        default: pos
        }
    }
}

/// The floating glass bar at the bottom of "In a sentence": clear glass with a
/// bookmark (filled once saved). The word page's Save button is accent-tinted instead.
struct GlassBarButton: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(colorScheme == .dark ? Theme.accent : Theme.label)
                    .accessibilityHidden(true)
                Text(title)
                    .glossFont(.body, weight: .semibold)
                    .foregroundStyle(Theme.label)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .glassEffect(.regular.interactive(), in: .capsule)
        .sensoryFeedback(.success, trigger: isOn) { _, new in new }
    }
}

/// Opens "In a sentence": iPad shows it as a sheet (iPhone pushes a Route instead).
struct ContextRequest: Identifiable, Hashable {
    let phrase: String
    var sentence = ""
    var explainOnAppear = false
    var id: String { phrase + "\u{1F}" + sentence }
}

extension View {
    /// iPad: "In a sentence" as a centred form sheet, with its own navigation for word pages.
    func inSentenceSheet(_ request: Binding<ContextRequest?>) -> some View {
        sheet(item: request) { item in
            NavigationStack {
                InSentenceView(phrase: item.phrase, initialSentence: item.sentence,
                               explainOnAppear: item.explainOnAppear, isSheet: true)
            }
            .presentationSizing(.form)
        }
    }
}
