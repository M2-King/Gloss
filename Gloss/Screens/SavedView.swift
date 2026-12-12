import SwiftData
import SwiftUI

/// Saved (the Word Book): a count line, All / Learning / Known, the
/// "words to review" card, saved phrases with their sentences, and the saved
/// words with their familiarity rings.
struct SavedView: View {
    var openReview: () -> Void = {}

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", learning = "Learning", known = "Known"
        var id: Self { self }
    }

    private struct WordGroup: Identifiable {
        let title: String
        let words: [SavedWord]
        var id: String { title }
    }

    @Environment(\.dictionary) private var dictionary
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \SavedWord.added, order: .reverse) private var saved: [SavedWord]
    @Query(sort: \SavedPhrase.added, order: .reverse) private var phrases: [SavedPhrase]
    @State private var filter: Filter = .all
    /// iPad: "In a sentence" as a sheet.
    @State private var contextSheet: ContextRequest?
    @State private var meanings: [String: String] = [:]
    @State private var now = Date.now

    private var isNocturne: Bool { colorScheme == .dark }
    private var dueCount: Int { saved.filter { $0.isDue(at: now) }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    // At accessibility text sizes the iPad columns get too narrow.
                    if sizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
                        padLayout
                    } else {
                        phoneLayout
                    }
                }
                .padding(.bottom, 32)
            }
            .background(GlossBackground())
            .toolbar(.hidden, for: .navigationBar)
            .glossDestinations()
        }
        .inSentenceSheet($contextSheet)
        .onAppear { now = .now }
        .onChange(of: saved.map(\.word), initial: true) { _, words in
            let found = dictionary.summaries(words: words)
            meanings = found.mapValues { $0.shortDef.asListMeaning }
            ReadyMarker.signal(.saved)
        }
    }

    // MARK: Layouts

    private var phoneLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.top, 8)
            filterPicker
                .padding(.top, 16)
            if dueCount > 0 {
                reviewCard
                    .padding(.top, 18)
            }
            wordList(columns: 1)
                .padding(.top, 24)
        }
        .padding(.horizontal, sizeClass == .regular ? Theme.padMargin : Theme.margin)
        .readableWidth()
    }

    /// iPad: the filter and the review card on the left, the words in two columns.
    private var padLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.top, 8)
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 18) {
                    filterPicker
                    if dueCount > 0 {
                        reviewCard
                    }
                }
                .frame(width: 360)
                wordList(columns: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, Theme.padMargin)
    }

    // MARK: Parts

    private var header: some View {
        ScreenTitle("Saved", below: countLine)
    }

    private var countLine: String {
        guard !saved.isEmpty || !phrases.isEmpty else { return "No words yet" }
        var parts = [saved.count == 1 ? "1 word" : "\(saved.count) words"]
        if !phrases.isEmpty { parts.append(phrases.count == 1 ? "1 phrase" : "\(phrases.count) phrases") }
        parts.append("\(dueCount) ready to review")
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var filterPicker: some View {
        let picker = Picker("Filter words", selection: $filter) {
            ForEach(Filter.allCases) { item in
                Text(item.rawValue).tag(item)
            }
        }
        if dynamicTypeSize.isAccessibilitySize {
            // The segmented control's text doesn't grow with Dynamic Type; a menu does.
            HStack(spacing: 8) {
                Text("Show")
                    .glossFont(.body)
                    .foregroundStyle(Theme.secondaryLabel)
                picker
                    .pickerStyle(.menu)
                    .tint(Theme.label)
            }
        } else {
            // The system segmented control: on iOS 26 its selection already turns
            // into a glass lens that follows the finger when dragged.
            picker
                .pickerStyle(.segmented)
                .controlSize(.large)
        }
    }

    private var reviewCard: some View {
        // Text beside the Start button; stacked at accessibility text sizes.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(dueCount == 1 ? "1 word to review" : "\(dueCount) words to review")
                    .glossFont(.rowTitle)
                    .foregroundStyle(isNocturne ? Theme.label : Color.white)
                Text("About \(Self.duration(words: dueCount)), all in English.")
                    .glossFont(.callout)
                    .foregroundStyle(isNocturne ? Theme.secondaryLabel : Color.white.opacity(0.78))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: openReview) {
                Text("Start")
                    .glossFont(.callout, weight: .semibold)
                    .foregroundStyle(isNocturne ? Theme.onAccent : Theme.accent)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(isNocturne ? Theme.accent : Color.white))
                    .shadow(color: isNocturne ? Theme.glow : .clear, radius: 10)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start review")
            .accessibilityHint("Reviews the words that are due")
        }
        .padding(.vertical, 16)
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .background { reviewCardBackground }
    }

    @ViewBuilder
    private var reviewCardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        if isNocturne {
            shape.fill(Theme.card)
                .overlay(alignment: .topLeading) {
                    Ellipse()
                        .fill(RadialGradient(colors: [Theme.glow, Theme.glow.opacity(0)], center: .center,
                                             startRadius: 0, endRadius: 120))
                        .frame(width: 240, height: 200)
                        .offset(x: -60, y: -80)
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Theme.violetLine, lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 17, y: 14)
        } else {
            shape.fill(Theme.accent)
        }
    }

    @ViewBuilder
    private func wordList(columns: Int) -> some View {
        let groups = self.groups
        // Phrases have no Leitner box, so they show under All only.
        let shownPhrases = filter == .all ? phrases : []
        if groups.isEmpty && shownPhrases.isEmpty {
            Text(emptyText)
                .glossFont(.callout)
                .foregroundStyle(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 24) {
                if !shownPhrases.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ListCaption(text: "Phrases")
                        SplitColumns(items: shownPhrases, columns: columns) { slice in
                            GroupedCard(items: slice) { item in
                                phraseRow(item)
                            }
                        }
                    }
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        ListCaption(text: group.title)
                        SplitColumns(items: group.words, columns: columns) { slice in
                            GroupedCard(items: slice) { word in
                                row(word)
                            }
                        }
                    }
                }
            }
        }
    }

    /// A saved phrase with its sentence (or its meaning) under it; opens "In a sentence".
    @ViewBuilder
    private func phraseRow(_ item: SavedPhrase) -> some View {
        let label = SavedPhraseRow(phrase: item.phrase, detail: item.sentence.isEmpty ? item.meaning : item.sentence)
        if sizeClass == .regular {
            Button {
                contextSheet = ContextRequest(phrase: item.phrase, sentence: item.sentence)
            } label: { label }
            .buttonStyle(.plain)
        } else {
            NavigationLink(value: Route.context(phrase: item.phrase, sentence: item.sentence, explainOnAppear: false)) {
                label
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ word: SavedWord) -> some View {
        NavigationLink(value: Route.word(word.word)) {
            WordRow(word: word.word, meaning: meanings[word.word] ?? "") {
                FamiliarityRing(value: word.familiarity)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: Data

    /// Words added in the last seven days, then the rest.
    private var groups: [WordGroup] {
        let shown = saved.filter { word in
            switch filter {
            case .all: true
            case .learning: !word.isKnown
            case .known: word.isKnown
            }
        }
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now
        let recent = shown.filter { $0.added >= weekAgo }
        let older = shown.filter { $0.added < weekAgo }
        var out: [WordGroup] = []
        if !recent.isEmpty { out.append(WordGroup(title: "This week", words: recent)) }
        if !older.isEmpty { out.append(WordGroup(title: "Earlier", words: older)) }
        return out
    }

    private var emptyText: String {
        switch filter {
        case .all: "Words you save show up here. Tap “Save to Word Book” on any word page."
        case .learning: "No words to learn right now."
        case .known: "No known words yet. A word counts as known after a few right answers in Review."
        }
    }

    /// Roughly 40 seconds a word: "a minute", "two minutes" …
    static func duration(words: Int) -> String {
        let minutes = max(1, Int((Double(words) * 40 / 60).rounded()))
        if minutes == 1 { return "a minute" }
        let names = ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return (minutes <= 10 ? names[minutes - 2] : "\(minutes)") + " minutes"
    }
}

/// A saved phrase: the phrase, then its sentence on up to two lines.
struct SavedPhraseRow: View {
    let phrase: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(phrase)
                    .glossFont(.rowTitle)
                    .foregroundStyle(Theme.label)
                if !detail.isEmpty {
                    Text(detail)
                        .glossFont(.rowSubtitle)
                        .foregroundStyle(Theme.secondaryLabel)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Chevron()
        }
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Familiarity ring: box ÷ 5, drawn from the top.
struct FamiliarityRing: View {
    let value: Double
    var size: CGFloat = 26

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.ringTrack, lineWidth: 3)
            Circle()
                .trim(from: 0, to: min(max(value, 0), 1))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: colorScheme == .dark ? Theme.glow : .clear, radius: 4)
        }
        .frame(width: size - 6, height: size - 6)
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Familiarity \(Int((value * 100).rounded())) percent")
    }
}

/// Lays items out in side-by-side columns: top to bottom, then left to right.
struct SplitColumns<Item: Identifiable, Column: View>: View {
    let items: [Item]
    let columns: Int
    var spacing: CGFloat = 20
    @ViewBuilder let column: ([Item]) -> Column

    var body: some View {
        if columns <= 1 {
            column(items)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        } else {
            let perColumn = Int((Double(items.count) / Double(columns)).rounded(.up))
            HStack(alignment: .top, spacing: spacing) {
                ForEach(0..<columns, id: \.self) { index in
                    let slice = Array(items.dropFirst(index * perColumn).prefix(perColumn))
                    Group {
                        if slice.isEmpty {
                            Color.clear.frame(height: 1)
                        } else {
                            column(slice)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
        }
    }
}
