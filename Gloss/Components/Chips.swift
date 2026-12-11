import SwiftUI

/// Small grey label chip (part of speech, frequency band, register).
struct LabelChip: View {
    let text: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .glossFont(.chip)
            .foregroundStyle(Theme.chipLabel)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(Theme.chip))
            .overlay(Capsule().strokeBorder(colorScheme == .dark ? Color.white.opacity(0.10) : .clear, lineWidth: 1))
    }
}

/// Domain tag on a sense, e.g. SCIENCE.
struct DomainTag: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .glossFont(.tag)
            .foregroundStyle(Theme.chipLabel)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
    }
}

/// "Often used with" chip: the headword in bold, the rest in grey.
struct CollocationChip: View {
    let phrase: String
    let headword: String
    var onCard = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(attributed)
            .glossFont(.callout)
            .foregroundStyle(Theme.secondaryLabel)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(colorScheme == .dark ? Color.white.opacity(0.08) : .clear, lineWidth: 1))
            .accessibilityLabel(phrase)
    }

    /// On a grey card (iPad) the chip is white, or a faint light fill in dark mode.
    private var fill: Color {
        guard onCard else { return Theme.card }
        return colorScheme == .dark ? Color.white.opacity(0.06) : Color.white
    }

    private var attributed: AttributedString {
        var text = AttributedString(phrase)
        if let range = text.range(of: headword, options: .caseInsensitive) {
            text[range].inlinePresentationIntent = .stronglyEmphasized
            text[range].foregroundColor = Theme.label
        }
        return text
    }
}

/// Outlined chip for opposites; tapping opens the word.
struct OutlineChip: View {
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .glossFont(.callout)
                .foregroundStyle(Theme.label)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens this word")
    }
}

/// Recent-search chip on the empty search screen.
struct RecentChip: View {
    let text: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Text(text)
                .glossFont(.callout, weight: .medium)
                .foregroundStyle(Theme.label)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().strokeBorder(colorScheme == .dark ? Color.white.opacity(0.08) : .clear, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Searches for this word again")
    }
}
