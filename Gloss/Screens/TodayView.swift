import SwiftData
import SwiftUI

/// Tab 1: date line, large title, Word of the Day card and the Recent list.
struct TodayView: View {
    @Environment(\.dictionary) private var dictionary
    @Query(sort: \HistoryItem.viewed, order: .reverse) private var history: [HistoryItem]
    @State private var path: [Route] = LaunchOptions.current.screen == .word ? [.word(LaunchOptions.sampleWord)] : []
    @State private var showSettings = false
    @State private var wordOfDay: EntrySummary?
    @State private var wordOfDayExample: String?
    @State private var recent: [EntrySummary] = []

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                Group {
                    if sizeClass == .regular {
                        // iPad: the Word of the Day and Recent side by side.
                        VStack(alignment: .leading, spacing: 0) {
                            titleRow
                                .padding(.top, 8)
                            // Stacked at accessibility text sizes (half the width is too narrow).
                            let layout = typeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
                                : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                            layout {
                                wordOfDayCard
                                    .frame(maxWidth: .infinity)
                                recentSection
                                    .frame(maxWidth: .infinity)
                            }
                            .padding(.top, 18)
                        }
                        .padding(.horizontal, Theme.padMargin)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            titleRow
                                .padding(.top, 8)
                            wordOfDayCard
                                .padding(.top, 18)
                            recentSection
                                .padding(.top, 28)
                        }
                        .padding(.horizontal, Theme.margin)
                        .readableWidth()
                    }
                }
                .padding(.bottom, 32)
            }
            .background(GlossBackground(glowTop: -330))
            .toolbar(.hidden, for: .navigationBar)
            .glossDestinations()
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .task {
            loadWordOfDay()
            ReadyMarker.signal(.today)
        }
        .onChange(of: history.map(\.word), initial: true) { _, words in
            let found = dictionary.summaries(words: Array(words.prefix(4)))
            recent = words.prefix(4).compactMap { found[$0] }
        }
    }

    private var titleRow: some View {
        ScreenTitle(title: "Today", above: Self.dateLine(.now)) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .tint(Theme.label)
            .accessibilityLabel("Settings")
        }
    }

    @ViewBuilder
    private var wordOfDayCard: some View {
        if let wordOfDay {
            WordOfDayCard(entry: wordOfDay, example: wordOfDayExample) {
                Speaker.shared.speak(wordOfDay.word)
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.hero))
            .onTapGesture { path.append(.word(wordOfDay.word)) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { path.append(.word(wordOfDay.word)) }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Recent") {
                if !recent.isEmpty {
                    NavigationLink(value: Route.history) {
                        Text("See All")
                            .glossFont(.body)
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            if recent.isEmpty {
                Text("Words you look up will show here.")
                    .glossFont(.callout)
                    .foregroundStyle(Theme.secondaryLabel)
                    .padding(.top, 10)
            } else {
                GroupedCard(items: recent) { entry in
                    NavigationLink(value: Route.word(entry.word)) {
                        WordRow(word: entry.word, meaning: entry.shortDef.asListMeaning)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 10)
            }
        }
    }

    private func loadWordOfDay() {
        let entry: EntrySummary?
        if LaunchOptions.current.usesSampleData {
            entry = dictionary.summary(word: LaunchOptions.sampleWord)
        } else {
            entry = dictionary.wordOfTheDay()
        }
        wordOfDay = entry
        wordOfDayExample = entry.flatMap { dictionary.firstExample(id: $0.id) }
    }

    static func dateLine(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_US"))
            .weekday(.wide).month(.wide).day()).uppercased()
    }
}

extension String {
    /// One-line meaning for lists: no capital at the start, no full stop at the end.
    var asListMeaning: String {
        var s = self
        if s.hasSuffix(".") { s.removeLast() }
        guard let first = s.first else { return s }
        let second = s.dropFirst().first
        // Keep "I", "TV" and other capitals that start an all-caps word.
        if second.map({ $0.isUppercase }) == true { return s }
        return first.lowercased() + s.dropFirst()
    }
}
