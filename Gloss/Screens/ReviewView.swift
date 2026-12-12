import SwiftData
import SwiftUI

/// Review: one card per word that is due. "Show meaning" reveals the definition
/// and an example; "I know it" moves the word up one Leitner box and "Still
/// learning" sends it back to box 1. A done screen comes at the end.
struct ReviewView: View {
    /// True while the Review tab is on screen; a new round starts when it
    /// becomes active and the last one is over.
    var isActive = true
    var close: () -> Void = {}

    @Environment(\.dictionary) private var dictionary
    @Environment(\.modelContext) private var context
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \SavedWord.due) private var saved: [SavedWord]

    @State private var queue: [String] = []
    @State private var entries: [String: Entry] = [:]
    @State private var index = 0
    @State private var revealed = false
    /// "Review again" is practice: it doesn't move words between boxes.
    @State private var practice = false
    @State private var started = false

    private var isNocturne: Bool { colorScheme == .dark }
    private var isPad: Bool { sizeClass == .regular }
    private var margin: CGFloat { isPad ? Theme.padMargin : Theme.margin }
    private var isDone: Bool { started && !queue.isEmpty && index >= queue.count }
    private var current: Entry? {
        queue.indices.contains(index) ? entries[queue[index]] : nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if let entry = current {
                        cards(entry)
                            .padding(.top, 24)
                    } else if isDone {
                        finished
                    } else if started {
                        nothingDue
                    }
                }
                .padding(.horizontal, margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: isPad ? 1000 : 720)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                bottomButtons
                    .padding(.horizontal, margin)
                    .padding(.bottom, 8)
                    .frame(maxWidth: isPad ? 560 : 720)
                    .frame(maxWidth: .infinity)
            }
            .background(GlossBackground(glowTop: -120))
            .toolbar(.hidden, for: .navigationBar)
            // As in the design, a review round is full screen; Close leaves it.
            .toolbar(.hidden, for: .tabBar)
        }
        .onChange(of: isActive, initial: true) { _, active in
            if active { startIfNeeded() }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 14) {
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .tint(Theme.label)
                .accessibilityLabel("Close review")
                Spacer()
                Text(progressLabel)
                    .glossFont(.callout, weight: .semibold)
                    .foregroundStyle(Theme.chipLabel)
                    // VoiceOver reads the counter and the bar as one element
                    // (the 4 pt bar on its own was too small to find).
                    .accessibilityLabel(progressSpoken)
                    .accessibilityValue(queue.isEmpty || isDone ? "" : "\(Int((progress * 100).rounded())) percent")
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            if !queue.isEmpty {
                ProgressBar(value: progress)
                    .accessibilityHidden(true)
            }
        }
    }

    private var progressLabel: String {
        if queue.isEmpty { return "Review" }
        if isDone { return "Done" }
        return "\(index + 1) of \(queue.count)"
    }

    private var progressSpoken: String {
        if queue.isEmpty || isDone { return progressLabel }
        return "Word \(index + 1) of \(queue.count)"
    }

    private var progress: Double {
        guard !queue.isEmpty else { return 0 }
        return isDone ? 1 : Double(index + 1) / Double(queue.count)
    }

    // MARK: Cards

    @ViewBuilder
    private func cards(_ entry: Entry) -> some View {
        // One card, as on iPhone, at accessibility text sizes.
        if isPad && !typeSize.isAccessibilitySize {
            // iPad: the word on the left, its meaning on the right.
            HStack(alignment: .top, spacing: 24) {
                wordCard(entry, withMeaning: false)
                    .frame(maxHeight: .infinity, alignment: .top)
                meaningCard(entry)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            wordCard(entry, withMeaning: true)
        }
    }

    private func wordCard(_ entry: Entry, withMeaning: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("WHAT DOES IT MEAN?")
                .glossFont(.capsLabel)
                .foregroundStyle(Theme.secondaryLabel)
            Text(entry.word)
                .glossFont(.cardWord)
                .foregroundStyle(isNocturne ? Color.white : Theme.label)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            if let dots = StressDots(entry: entry.summary, textStyle: .body, spacing: 14, showsHint: false) {
                dots.padding(.top, 10)
            }
            IPAButton(ipa: entry.summary.ipa ?? "Listen", style: .soft) {
                Speaker.shared.speak(entry.word)
            }
            .padding(.top, 18)
            if withMeaning {
                meaning(entry)
                    .padding(.top, 22)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { ReviewCardBackground() }
    }

    private func meaningCard(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("MEANING")
                .glossFont(.capsLabel)
                .foregroundStyle(Theme.secondaryLabel)
            meaning(entry, divider: false)
                .padding(.top, 18)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { ReviewCardBackground() }
    }

    @ViewBuilder
    private func meaning(_ entry: Entry, divider: Bool = true) -> some View {
        if revealed {
            VStack(alignment: .leading, spacing: 8) {
                if divider {
                    Rectangle()
                        .fill(Theme.separator)
                        .frame(height: 1)
                        .padding(.bottom, 14)
                }
                Text(entry.senses.first?.definition ?? entry.summary.shortDef)
                    .glossFont(.sectionHeader, weight: .semibold)
                    .foregroundStyle(Theme.label)
                    .fixedSize(horizontal: false, vertical: true)
                if let example = entry.senses.first?.examples.first ?? entry.firstExample {
                    Text(example)
                        .glossFont(.example)
                        .foregroundStyle(Theme.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .transition(.opacity)
        } else {
            Text("Say the meaning in your head first. Then check.")
                .glossFont(.callout)
                .foregroundStyle(Theme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: End states

    private var finished: some View {
        let count = queue.count
        return EndState(symbol: "checkmark",
                        title: "That’s all for today",
                        message: "\(count == 1 ? "1 word" : "\(count) words") reviewed. \(nextRound)") {
            Button("Review again") { begin(with: queue, practice: true) }
                .glossFont(.body)
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .padding(.top, 6)
        }
    }

    private var nothingDue: some View {
        EndState(symbol: "rectangle.stack",
                 title: saved.isEmpty ? "Nothing to review yet" : "Nothing to review right now",
                 message: saved.isEmpty
                    ? "Save words from any word page. They come back here when it’s time to review them."
                    : nextRound) {
            EmptyView()
        }
    }

    /// "The next round is tomorrow." / "… in 3 days."
    private var nextRound: String {
        let calendar = Calendar.current
        guard let next = saved.map(\.due).filter({ $0 > .now }).min() else {
            return "The next round is tomorrow."
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now),
                                           to: calendar.startOfDay(for: next)).day ?? 1
        return days <= 1 ? "The next round is tomorrow." : "The next round is in \(days) days."
    }

    // MARK: Buttons

    @ViewBuilder
    private var bottomButtons: some View {
        if current != nil {
            if revealed {
                HStack(spacing: 10) {
                    ReviewButton(title: "Still learning", prominent: false) { answer(knowIt: false) }
                    ReviewButton(title: "I know it", prominent: true) { answer(knowIt: true) }
                }
            } else {
                ReviewButton(title: "Show meaning", prominent: true) {
                    withAnimation(.easeOut(duration: 0.2)) { revealed = true }
                }
            }
        } else if started {
            ReviewButton(title: "Back to Saved", prominent: true, action: close)
        }
    }

    // MARK: Actions

    private func startIfNeeded() {
        // Keep a round that is still going.
        if started && current != nil { return }
        let now = Date.now
        begin(with: saved.filter { $0.isDue(at: now) }.map(\.word), practice: false)
    }

    private func begin(with words: [String], practice: Bool) {
        var found: [String: Entry] = [:]
        for word in words {
            if let summary = dictionary.summary(word: word), let entry = dictionary.entry(id: summary.id) {
                found[word] = entry
            }
        }
        entries = found
        queue = words.filter { found[$0] != nil }
        index = 0
        revealed = false
        self.practice = practice
        started = true
        ReadyMarker.signal(.review)
    }

    private func answer(knowIt: Bool) {
        guard queue.indices.contains(index) else { return }
        let word = queue[index]
        if !practice, let item = saved.first(where: { $0.word == word }) {
            if knowIt {
                Leitner.knowIt(item)
            } else {
                Leitner.stillLearning(item)
            }
            try? context.save()
        }
        withAnimation(.snappy) {
            revealed = false
            index += 1
        }
    }
}

/// The review card surface: grey in light mode; Nocturne card with a faint
/// border and a deep shadow in dark mode.
struct ReviewCardBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.review, style: .continuous)
        let isNocturne = colorScheme == .dark
        shape.fill(Theme.card)
            .overlay(shape.strokeBorder(isNocturne ? Color.white.opacity(0.08) : .clear, lineWidth: 1))
            .shadow(color: isNocturne ? .black.opacity(0.5) : .black.opacity(0.04),
                    radius: isNocturne ? 30 : 2, y: isNocturne ? 30 : 1)
    }
}

/// Thin progress bar under the review header.
struct ProgressBar: View {
    let value: Double

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isNocturne = colorScheme == .dark
        Capsule()
            .fill(isNocturne ? Color.white.opacity(0.10) : Color(red: 118 / 255, green: 118 / 255, blue: 128 / 255).opacity(0.2))
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: geo.size.width * min(max(value, 0), 1))
                        .shadow(color: isNocturne ? Theme.violet : .clear, radius: 5)
                }
            }
            .animation(.snappy, value: value)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

/// Full-width review button: accent ("Show meaning", "I know it") or quiet
/// ("Still learning").
struct ReviewButton: View {
    let title: String
    let prominent: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isNocturne = colorScheme == .dark
        Button(action: action) {
            Text(title)
                .glossFont(.body, weight: .semibold)
                .foregroundStyle(prominent ? Theme.onAccent : Theme.label)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background {
                    Capsule().fill(prominent ? Theme.accent : (isNocturne ? Color(red: 30 / 255, green: 31 / 255, blue: 40 / 255).opacity(0.9) : Color(UIColor(hex: 0xF2F2F7))))
                }
                .overlay {
                    if !prominent {
                        Capsule().strokeBorder(isNocturne ? Color.white.opacity(0.10) : Color(UIColor(hex: 0xE3E3E8)), lineWidth: 1)
                    }
                }
                .shadow(color: shadowColor(isNocturne: isNocturne),
                        radius: prominent && isNocturne ? 15 : 13, y: prominent && isNocturne ? 0 : 10)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // Floating buttons grow with Dynamic Type, but not so far that they cover the card.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func shadowColor(isNocturne: Bool) -> Color {
        switch (prominent, isNocturne) {
        case (true, true): Theme.glow
        case (true, false): Color.black.opacity(0.2)
        case (false, true): Color.black.opacity(0.5)
        case (false, false): Color.clear
        }
    }
}

/// Done and empty states: an icon in a soft circle, a title and a line of text.
struct EndState<Extra: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var extra: () -> Extra

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isNocturne = colorScheme == .dark
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 88, height: 88)
                .background(Circle().fill(Theme.softAccent))
                .overlay(Circle().strokeBorder(isNocturne ? Theme.violetLine : .clear, lineWidth: 1))
                .shadow(color: isNocturne ? Theme.glow : .clear, radius: 20)
                .accessibilityHidden(true)
            Text(title)
                .glossFont(.topHit)
                .foregroundStyle(Theme.label)
                .multilineTextAlignment(.center)
                .padding(.top, 22)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .glossFont(.body)
                .foregroundStyle(Theme.secondaryLabel)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            extra()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 108)
    }
}
