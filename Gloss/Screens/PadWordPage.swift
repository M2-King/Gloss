import SwiftUI

/// The iPad word page (design/iPad.html): one wide word card on top, then a row
/// of three equal cards: similar words, "Often used with" + "Opposite", and
/// "Where it comes from".
///
/// In landscape the word card is split in two halves (the word on the left,
/// the meanings on the right). In portrait or a narrow window the halves stack
/// and the bottom cards wrap to two columns, or one.
struct PadWordPage: View {
    let entry: Entry
    let links: [String: TokenLink]
    let isSaved: Bool
    let shareText: String
    let onBack: () -> Void
    let onSave: () -> Void
    let onOpen: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 1296

    private var isNocturne: Bool { colorScheme == .dark }
    private var sideBySide: Bool { width >= 1000 }
    /// Secondary text on the word card.
    private var soft: Color { isNocturne ? Theme.secondaryLabel : Color.white.opacity(0.88) }
    private var cardText: Color { isNocturne ? Theme.label : Color.white }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            wordCard
            bottomCards
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width = newWidth
        }
    }

    // MARK: Word card

    private var wordCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            topRow
            if sideBySide {
                HStack(alignment: .top, spacing: 56) {
                    wordHalf
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    HStack(alignment: .top, spacing: 0) {
                        Rectangle()
                            .fill(dividerColor)
                            .frame(width: 1)
                        meaningsHalf
                            .padding(.leading, 48)
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 28)
            } else {
                wordHalf
                    .padding(.top, 28)
                Rectangle()
                    .fill(dividerColor)
                    .frame(height: 1)
                    .padding(.vertical, 32)
                meaningsHalf
            }
        }
        .padding(.top, 36)
        .padding(.horizontal, 44)
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            HeroCardBackground(cornerRadius: 32, ringScale: 1.55, ringAlignment: .topLeading,
                               ringOffset: CGSize(width: 245, height: -97))
        }
    }

    private var dividerColor: Color {
        isNocturne ? Color.white.opacity(0.10) : Color.white.opacity(0.16)
    }

    private var topRow: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                CardIcon(systemImage: "chevron.left")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer(minLength: 8)
            ShareLink(item: shareText) {
                CardIcon(systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
            savePill
        }
    }

    private var savePill: some View {
        Button(action: onSave) {
            HStack(spacing: 8) {
                Image(systemName: isSaved ? "checkmark" : "bookmark")
                    .font(.system(size: 15, weight: .semibold))
                Text(isSaved ? "Saved" : "Save to Word Book")
                    .glossFont(.callout, weight: .semibold)
                    .lineLimit(1)
            }
            .foregroundStyle(savePillText)
            .padding(.leading, 14)
            .padding(.trailing, 18)
            .frame(minHeight: 44)
            .background(Capsule().fill(savePillFill))
            .overlay(Capsule().strokeBorder(isSaved && isNocturne ? Color.white.opacity(0.14) : .clear, lineWidth: 1))
            .shadow(color: !isSaved && isNocturne ? Theme.violet.opacity(0.35) : .clear, radius: 11)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("s", modifiers: .command)
        .sensoryFeedback(.success, trigger: isSaved) { _, new in new }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityLabel(isSaved ? "Saved to Word Book" : "Save to Word Book")
        .accessibilityHint(isSaved ? "Removes the word from your Word Book" : "Adds the word to your Word Book")
    }

    private var savePillFill: Color {
        switch (isSaved, isNocturne) {
        case (false, false): Color.white
        case (false, true): Theme.accent
        case (true, false): Color.white.opacity(0.14)
        case (true, true): Color.white.opacity(0.08)
        }
    }

    private var savePillText: Color {
        switch (isSaved, isNocturne) {
        case (false, false): Theme.accent
        case (false, true): Theme.onAccent
        case (true, _): cardText
        }
    }

    private var wordHalf: some View {
        let summary = entry.summary
        return VStack(alignment: .leading, spacing: 0) {
            Text(labelLine)
                .glossFont(.capsLabel)
                .foregroundStyle(soft)
            Text(summary.word)
                .glossFont(.headwordHero)
                .foregroundStyle(Color.white)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
            if let dots = StressDots(entry: summary, style: isNocturne ? .standard : .inverted,
                                     textStyle: .definition, hintStyle: .callout, spacing: 16) {
                dots.padding(.top, 18)
            }
            FlowLayout(spacing: 8, lineSpacing: 8) {
                if let uk = summary.ipaUK {
                    IPAButton(region: "UK", ipa: uk, style: .hero, textStyle: .example) {
                        Speaker.shared.speak(summary.word, voice: .uk)
                    }
                }
                if let us = summary.ipaUS {
                    IPAButton(region: "US", ipa: us, style: .hero, textStyle: .example) {
                        Speaker.shared.speak(summary.word, voice: .us)
                    }
                }
                if summary.ipaUK == nil && summary.ipaUS == nil {
                    IPAButton(region: "UK", ipa: "Listen", style: .hero, textStyle: .example) {
                        Speaker.shared.speak(summary.word, voice: .uk)
                    }
                    IPAButton(region: "US", ipa: "Listen", style: .hero, textStyle: .example) {
                        Speaker.shared.speak(summary.word, voice: .us)
                    }
                }
            }
            .padding(.top, 30)
        }
    }

    /// "ADJECTIVE · LESS COMMON · FORMAL"
    private var labelLine: String {
        let summary = entry.summary
        return ([summary.pos, summary.band.title] + [summary.register].compactMap { $0 })
            .joined(separator: " · ")
            .uppercased()
    }

    private var meaningsHalf: some View {
        let severalPOS = Set(entry.senses.map(\.pos)).count > 1
        let emphasis = Set([entry.word.lowercased()] + entry.forms)
        return VStack(alignment: .leading, spacing: 0) {
            Text("MEANINGS")
                .glossFont(.capsLabel)
                .foregroundStyle(soft)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 20)
            ForEach(Array(entry.senses.enumerated()), id: \.element.id) { index, sense in
                let posChanged = index == 0 || entry.senses[index - 1].pos != sense.pos
                if index > 0 {
                    Rectangle()
                        .fill(isNocturne ? Color.white.opacity(0.08) : Color.white.opacity(0.14))
                        .frame(height: 1)
                        .padding(.leading, posChanged && severalPOS ? 0 : 40)
                        .padding(.vertical, 24)
                }
                if posChanged && severalPOS {
                    Text(sense.pos.uppercased())
                        .glossFont(.capsLabel)
                        .foregroundStyle(soft)
                        .padding(.bottom, 12)
                        .accessibilityAddTraits(.isHeader)
                }
                HStack(alignment: .top, spacing: 14) {
                    HeroNumberBadge(number: index + 1)
                    VStack(alignment: .leading, spacing: 6) {
                        if let domain = sense.domain {
                            Text(domain.uppercased())
                                .glossFont(.tag)
                                .foregroundStyle(isNocturne ? Theme.chipLabel : Color.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isNocturne ? Color.white.opacity(0.08) : Color.white.opacity(0.16)))
                        }
                        TappableText(sense.definition, style: .heroDefinition, color: cardText,
                                     emphasis: emphasis, links: links,
                                     underlineColor: isNocturne ? Theme.accent : Color.white.opacity(0.7),
                                     emphasisColor: cardText) { onOpen($0.word) }
                        if let example = sense.examples.first {
                            TappableText(example, style: .heroExample,
                                         color: isNocturne ? Theme.secondaryLabel : Color.white.opacity(0.8),
                                         emphasis: emphasis, links: links,
                                         underlineColor: isNocturne ? Theme.accent : Color.white.opacity(0.7),
                                         emphasisColor: cardText) { onOpen($0.word) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .contain)
            }
        }
    }

    // MARK: Bottom cards

    private enum BottomCard: Hashable {
        case similar, usage, origin
    }

    private var bottomKinds: [BottomCard] {
        var kinds: [BottomCard] = []
        if !entry.synonyms.isEmpty { kinds.append(.similar) }
        if !entry.collocations.isEmpty || !entry.antonyms.isEmpty { kinds.append(.usage) }
        if !entry.origin.isEmpty { kinds.append(.origin) }
        return kinds
    }

    /// Three columns in landscape; two, or one, when there is less room
    /// (one fewer at accessibility text sizes).
    private var columns: Int {
        let big = typeSize.isAccessibilitySize
        let fits = width >= 1000 ? (big ? 2 : 3) : (width >= 640 && !big ? 2 : 1)
        return max(1, min(fits, bottomKinds.count))
    }

    @ViewBuilder
    private var bottomCards: some View {
        let kinds = bottomKinds
        let perRow = columns
        if !kinds.isEmpty {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(Array(stride(from: 0, to: kinds.count, by: perRow)), id: \.self) { start in
                    let row = Array(kinds[start..<min(start + perRow, kinds.count)])
                    HStack(alignment: .top, spacing: 24) {
                        ForEach(row, id: \.self) { kind in
                            card(kind)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(28)
                                .cardBackground(radius: 26)
                        }
                        ForEach(0..<(perRow - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                    // Every card in a row is as tall as the tallest one.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private func card(_ kind: BottomCard) -> some View {
        switch kind {
        case .similar: similarCard
        case .usage: usageCard
        case .origin: originCard
        }
    }

    private var similarCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(entry.similarTitle)
            VStack(spacing: 0) {
                ForEach(Array(entry.synonyms.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Rectangle().fill(Theme.separator).frame(height: 1)
                    }
                    Button { onOpen(item.word) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.word)
                                .glossFont(.rowTitleLarge)
                                .foregroundStyle(Theme.label)
                            if let line = item.note ?? item.meaning {
                                Text(line)
                                    .glossFont(.example)
                                    .foregroundStyle(Theme.secondaryLabel)
                                    .lineLimit(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Opens this word")
                }
            }
            .padding(.top, 6)
        }
    }

    private var usageCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !entry.collocations.isEmpty {
                SectionHeader("Often used with")
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(entry.collocations, id: \.self) { phrase in
                        CollocationChip(phrase: phrase, headword: entry.word, onCard: true)
                    }
                }
                .padding(.top, 12)
            }
            if !entry.antonyms.isEmpty {
                SectionHeader("Opposite")
                    .padding(.top, entry.collocations.isEmpty ? 0 : 24)
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(entry.antonyms) { item in
                        OutlineChip(text: item.word) { onOpen(item.word) }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private var originCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader("Where it comes from")
            OriginTimeline(steps: timelineSteps)
                .padding(.top, 16)
        }
    }

    /// The last two steps of the word's history, then what it means today.
    private var timelineSteps: [OriginTimeline.Step] {
        let past = entry.origin.suffix(2).map {
            OriginTimeline.Step(label: $0.language.uppercased(), text: $0.text, isToday: false)
        }
        return past + [OriginTimeline.Step(label: "TODAY", text: entry.summary.shortDef.asListMeaning, isToday: true)]
    }
}

/// A 44 pt round icon button on the word card.
private struct CardIcon: View {
    let systemImage: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isNocturne = colorScheme == .dark
        Image(systemName: systemImage)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(isNocturne ? Theme.label : Color.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(isNocturne ? Color.white.opacity(0.08) : Color.white.opacity(0.14)))
            .overlay(Circle().strokeBorder(isNocturne ? Color.white.opacity(0.10) : .clear, lineWidth: 1))
            .contentShape(Circle())
    }
}

/// Numbered circle on the word card.
private struct HeroNumberBadge: View {
    let number: Int

    @Environment(\.colorScheme) private var colorScheme
    /// Grows with Dynamic Type (capped) so it keeps up with the definition beside it.
    @ScaledMetric(relativeTo: .footnote) private var textScale: CGFloat = 1
    private var scale: CGFloat { min(max(textScale, 1), 2) }

    var body: some View {
        let isNocturne = colorScheme == .dark
        Text("\(number)")
            .font(.system(size: 13 * scale, weight: .bold))
            .foregroundStyle(isNocturne ? Theme.accent : Color.white)
            .frame(width: 26 * scale, height: 26 * scale)
            .background(Circle().fill(isNocturne ? Theme.softAccent : Color.white.opacity(0.16)))
            .overlay(Circle().strokeBorder(isNocturne ? Theme.violetLine : .clear, lineWidth: 1))
            .padding(.top, 5)
            .accessibilityLabel("Meaning \(number)")
    }
}

/// "Where it comes from": a vertical timeline, oldest step first.
struct OriginTimeline: View {
    struct Step: Hashable {
        let label: String
        let text: String
        let isToday: Bool
    }

    let steps: [Step]

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isNocturne = colorScheme == .dark
        VStack(alignment: .leading, spacing: 20) {
            ForEach(steps, id: \.self) { step in
                HStack(alignment: .top, spacing: 16) {
                    dot(today: step.isToday, nocturne: isNocturne)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.label)
                            .glossFont(.tag)
                            .foregroundStyle(step.isToday ? (isNocturne ? Theme.accent : Theme.label) : Theme.secondaryLabel)
                        Text(step.text)
                            .glossFont(.rowTitle, weight: .regular)
                            .foregroundStyle(Theme.label)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .background(alignment: .topLeading) {
            // The line that joins the dots.
            Rectangle()
                .fill(isNocturne ? Color.white.opacity(0.10) : Color(UIColor(hex: 0xD8D8DC)))
                .frame(width: 2)
                .padding(.vertical, 8)
                .padding(.leading, 5)
        }
    }

    @ViewBuilder
    private func dot(today: Bool, nocturne: Bool) -> some View {
        if today {
            Circle()
                .fill(Theme.card)
                .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 2))
                .frame(width: 12, height: 12)
        } else {
            Circle()
                .fill(Theme.accent)
                .frame(width: 12, height: 12)
                .shadow(color: nocturne ? Theme.violet : .clear, radius: 5)
        }
    }
}
