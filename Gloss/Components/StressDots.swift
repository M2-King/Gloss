import SwiftUI

/// The signature element: the syllables in a row with a dot under each one,
/// a big accent dot under the stressed syllable and small grey dots under the
/// others, plus a hint such as “Say “phem” louder”.
struct StressDots: View {
    enum Style {
        /// On the normal background or a grey card.
        case standard
        /// On the black hero card in light mode (Word of the Day, iPad word card).
        case inverted
    }

    let syllables: [String]
    let stress: Int
    var style: Style = .standard
    var textStyle: GlossType = .body
    var hintStyle: GlossType = .caption
    var spacing: CGFloat = 16
    var showsHint = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Dots and gaps grow with the text (capped), so they don't look crowded at large sizes.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    private var isNocturne: Bool { colorScheme == .dark }
    private var scale: CGFloat { min(max(textScale, 1), 2) }
    private var hasHint: Bool { showsHint && syllables.count > 1 && syllables.indices.contains(stress) }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Largest sizes: the hint gets its own line, clear of the dots.
                VStack(alignment: .leading, spacing: 12 * scale) {
                    syllableRow(withHint: false)
                    if hasHint { hint }
                }
            } else {
                syllableRow(withHint: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func syllableRow(withHint: Bool) -> some View {
        FlowLayout(spacing: spacing * min(scale, 1.5), lineSpacing: 8 * scale) {
            ForEach(Array(syllables.enumerated()), id: \.offset) { index, syllable in
                syllableView(syllable, stressed: index == stress)
            }
            if withHint && hasHint {
                hint
                    .padding(.leading, 4)
                    .padding(.top, 2)
            }
        }
    }

    private var hint: some View {
        Text("Say “\(syllables[stress])” louder")
            .glossFont(hintStyle)
            .foregroundStyle(style == .inverted ? Color.white.opacity(0.88) : Theme.secondaryLabel)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func syllableView(_ syllable: String, stressed: Bool) -> some View {
        let dot: CGFloat = (stressed ? 8 : 4) * scale
        VStack(spacing: 6 * scale) {
            Text(syllable)
                .glossFont(textStyle, weight: stressed ? .bold : .regular)
                .foregroundStyle(textColor(stressed: stressed))
                .shadow(color: stressed && isNocturne ? Theme.violet : .clear, radius: 7)
            Circle()
                .fill(dotColor(stressed: stressed))
                .frame(width: dot, height: dot)
                .padding(.top, stressed ? 0 : 2 * scale)
                .shadow(color: stressed && isNocturne ? Theme.violet : .clear, radius: 5)
        }
        .fixedSize()
    }

    private func textColor(stressed: Bool) -> Color {
        switch (style, stressed) {
        case (.inverted, true): .white
        case (.inverted, false): .white.opacity(0.88)
        case (.standard, true): isNocturne ? .white : Theme.label
        case (.standard, false): Theme.secondaryLabel
        }
    }

    private func dotColor(stressed: Bool) -> Color {
        switch (style, stressed) {
        case (.inverted, true): .white
        case (.inverted, false): .white.opacity(0.55)
        case (.standard, true): Theme.accent
        case (.standard, false): Theme.quietDot
        }
    }

    private var accessibilityText: String {
        guard syllables.count > 1, syllables.indices.contains(stress) else {
            return "One syllable"
        }
        return "Syllables: \(syllables.joined(separator: ", ")). Say “\(syllables[stress])” louder."
    }
}

extension StressDots {
    /// Stress dots for an entry, or nothing when the syllables are unknown.
    init?(entry: EntrySummary, style: Style = .standard, textStyle: GlossType = .body,
          hintStyle: GlossType = .caption, spacing: CGFloat = 16, showsHint: Bool = true) {
        guard let stress = entry.stress, !entry.syllables.isEmpty else { return nil }
        self.init(syllables: entry.syllables, stress: stress, style: style, textStyle: textStyle,
                  hintStyle: hintStyle, spacing: spacing, showsHint: showsHint)
    }
}
