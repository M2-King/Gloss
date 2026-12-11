import SwiftData
import SwiftUI

/// The word page: headword, stress dots, UK/US pills, chips, meanings with
/// tap-to-look-up, "Similar words", "Often used with", "Opposite", and the
/// floating Save button. iPad (regular width) uses PadWordPage instead.
struct WordView: View {
    let word: String

    @Environment(\.dictionary) private var dictionary
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss
    @Query private var savedMatches: [SavedWord]
    @State private var entry: Entry?
    @State private var links: [String: TokenLink] = [:]
    @State private var loaded = false
    @State private var next: String?

    init(word: String) {
        self.word = word
        _savedMatches = Query(filter: #Predicate<SavedWord> { $0.word == word })
    }

    private var isSaved: Bool { !savedMatches.isEmpty }

    var body: some View {
        Group {
            if sizeClass == .regular {
                padBody
            } else {
                phoneBody
            }
        }
        .navigationDestination(item: $next) { WordView(word: $0) }
        .task(id: word) { load() }
    }

    private var padBody: some View {
        ScrollView {
            if let entry {
                PadWordPage(entry: entry, links: links, isSaved: isSaved, shareText: shareText(entry),
                            onBack: { dismiss() }, onSave: { toggleSaved(entry) }, onOpen: { next = $0 })
                    .padding(.horizontal, Theme.padMargin)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
            } else if loaded {
                notFound
            }
        }
        .background(GlossBackground(glowTop: -520))
        .toolbar(.hidden, for: .navigationBar)
    }

    private var notFound: some View {
        ContentUnavailableView("Not in the dictionary", systemImage: "book",
                               description: Text("“\(word)” isn't in Gloss yet."))
            .padding(.top, 80)
    }

    private var phoneBody: some View {
        ScrollView {
            if let entry {
                content(entry)
                    .padding(.horizontal, Theme.margin)
                    .padding(.bottom, 24)
                    .readableWidth()
            } else if loaded {
                notFound
            }
        }
        .background(GlossBackground(glowTop: -250))
        .safeAreaInset(edge: .bottom) {
            if let entry {
                GlassSaveButton(isSaved: isSaved) { toggleSaved(entry) }
                    .keyboardShortcut("s", modifiers: .command)
                    .padding(.horizontal, Theme.margin)
                    .padding(.bottom, 8)
                    .readableWidth(560)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        // As in the design, the word page shows the Save button instead of the tab bar.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if let entry {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Speaker.shared.speak(entry.word)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                    }
                    .tint(Theme.label)
                    .accessibilityLabel("Hear it")
                    ShareLink(item: shareText(entry)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .tint(Theme.label)
                    .accessibilityLabel("Share")
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ entry: Entry) -> some View {
        let summary = entry.summary
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.word)
                .glossFont(.headword)
                .foregroundStyle(Theme.label)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
                .padding(.top, 20)
                .accessibilityAddTraits(.isHeader)

            if let dots = StressDots(entry: summary) {
                dots.padding(.top, 12)
            }

            pronunciationPills(summary)
                .padding(.top, 18)

            FlowLayout(spacing: 6, lineSpacing: 6) {
                LabelChip(text: summary.pos)
                LabelChip(text: summary.band.title.lowercased())
                if let register = summary.register {
                    LabelChip(text: register)
                }
            }
            .padding(.top, 14)

            MeaningCard(entry: entry, links: links) { next = $0.word }
                .padding(.top, 24)

            if hasUnderlinedWords(entry) {
                Label("Tap an underlined word to look it up.", systemImage: "hand.point.up.left")
                    .glossFont(.caption)
                    .foregroundStyle(Theme.secondaryLabel)
                    .padding(.leading, 4)
                    .padding(.top, 12)
            }

            if !entry.synonyms.isEmpty {
                SectionHeader(entry.similarTitle)
                    .padding(.top, 30)
                GroupedCard(items: entry.synonyms) { item in
                    Button { next = item.word } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.word)
                                .glossFont(.rowTitle)
                                .foregroundStyle(Theme.label)
                            if let line = item.note ?? item.meaning {
                                Text(line)
                                    .glossFont(.rowSubtitle)
                                    .foregroundStyle(Theme.secondaryLabel)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                        .padding(.trailing, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Opens this word")
                }
                .padding(.top, 12)
            }

            if !entry.collocations.isEmpty {
                SectionHeader("Often used with")
                    .padding(.top, 30)
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(entry.collocations, id: \.self) { phrase in
                        CollocationChip(phrase: phrase, headword: summary.word)
                    }
                }
                .padding(.top, 12)
            }

            if !entry.antonyms.isEmpty {
                SectionHeader("Opposite")
                    .padding(.top, 30)
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(entry.antonyms) { item in
                        OutlineChip(text: item.word) { next = item.word }
                    }
                }
                .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func pronunciationPills(_ summary: EntrySummary) -> some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            if let uk = summary.ipaUK {
                IPAButton(region: "UK", ipa: uk) { Speaker.shared.speak(summary.word, voice: .uk) }
            }
            if let us = summary.ipaUS {
                IPAButton(region: "US", ipa: us) { Speaker.shared.speak(summary.word, voice: .us) }
            }
            if summary.ipaUK == nil && summary.ipaUS == nil {
                IPAButton(region: "UK", ipa: "Listen") { Speaker.shared.speak(summary.word, voice: .uk) }
                IPAButton(region: "US", ipa: "Listen") { Speaker.shared.speak(summary.word, voice: .us) }
            }
        }
    }

    private func load() {
        guard let summary = dictionary.summary(word: word), let full = dictionary.entry(id: summary.id) else {
            entry = nil
            loaded = true
            return
        }
        let texts = full.senses.flatMap { [$0.definition] + $0.examples.prefix(1) }
        links = dictionary.links(for: WordChunk.keys(in: texts))
        entry = full
        loaded = true
        ReadyMarker.signal(.word)
        if !LaunchOptions.current.usesSampleData {
            UserStore.recordView(of: full.word, in: context)
        }
    }

    /// Whether the meanings card shows any dotted underline (the headword itself is bold, not underlined).
    private func hasUnderlinedWords(_ entry: Entry) -> Bool {
        let own = Set([entry.word.lowercased()] + entry.forms)
        let texts = entry.senses.flatMap { [$0.definition] + $0.examples.prefix(1) }
        return WordChunk.keys(in: texts).contains { key in
            !own.contains(key) && (links[key].map { $0.band != .common } ?? false)
        }
    }

    private func toggleSaved(_ entry: Entry) {
        if let existing = savedMatches.first {
            context.delete(existing)
        } else {
            context.insert(SavedWord(word: entry.word))
        }
        try? context.save()
    }

    func shareText(_ entry: Entry) -> String {
        var text = "\(entry.word) (\(entry.summary.pos))"
        if let ipa = entry.summary.ipa { text += " \(ipa)" }
        text += "\n\(entry.summary.shortDef)"
        if let example = entry.firstExample { text += "\n“\(example)”" }
        return text
    }
}
