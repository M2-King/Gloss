import SwiftUI

/// Numbered senses, each with a simple definition, one example and an optional
/// domain tag. A small part-of-speech heading appears whenever the part of
/// speech changes between senses.
struct MeaningCard: View {
    let entry: Entry
    var links: [String: TokenLink] = [:]
    var onOpen: (TokenLink) -> Void = { _ in }

    @Environment(\.colorScheme) private var colorScheme

    private var hasSeveralPartsOfSpeech: Bool {
        Set(entry.senses.map(\.pos)).count > 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(entry.senses.enumerated()), id: \.element.id) { index, sense in
                let posChanged = index == 0 || entry.senses[index - 1].pos != sense.pos
                if index > 0 {
                    Rectangle()
                        .fill(Theme.separator)
                        .frame(height: 1)
                        .padding(.leading, posChanged && hasSeveralPartsOfSpeech ? 0 : 36)
                        .padding(.vertical, 16)
                }
                if posChanged && hasSeveralPartsOfSpeech {
                    Text(sense.pos.uppercased())
                        .glossFont(.capsLabel)
                        .foregroundStyle(Theme.secondaryLabel)
                        .padding(.bottom, 10)
                        .accessibilityAddTraits(.isHeader)
                }
                SenseRow(number: index + 1, sense: sense, entry: entry, links: links, onOpen: onOpen)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
    }
}

struct SenseRow: View {
    let number: Int
    let sense: Sense
    let entry: Entry
    var links: [String: TokenLink]
    var onOpen: (TokenLink) -> Void
    var definitionStyle: GlossType = .definition
    var exampleStyle: GlossType = .example

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NumberBadge(number: number)
            VStack(alignment: .leading, spacing: 6) {
                if let domain = sense.domain {
                    DomainTag(text: domain)
                }
                TappableText(sense.definition, style: definitionStyle, color: Theme.label,
                             emphasis: emphasis, links: links, onOpen: onOpen)
                if let example = sense.examples.first {
                    TappableText(example, style: exampleStyle, color: Theme.secondaryLabel,
                                 emphasis: emphasis, links: links, onOpen: onOpen)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }

    private var emphasis: Set<String> {
        Set([entry.word.lowercased()] + entry.forms)
    }
}

/// Numbered circle in the soft accent colour.
struct NumberBadge: View {
    let number: Int
    var size: CGFloat = 24

    @Environment(\.colorScheme) private var colorScheme
    /// Grows with Dynamic Type (capped) so it keeps up with the definition beside it.
    @ScaledMetric(relativeTo: .footnote) private var textScale: CGFloat = 1
    private var scale: CGFloat { min(max(textScale, 1), 2) }

    var body: some View {
        Text("\(number)")
            .font(.system(size: 13 * scale, weight: .bold))
            .foregroundStyle(Theme.accent)
            .frame(width: size * scale, height: size * scale)
            .background(Circle().fill(Theme.softAccent))
            .overlay(Circle().strokeBorder(colorScheme == .dark ? Theme.violetLine : .clear, lineWidth: 1))
            .padding(.top, 1)
            .accessibilityLabel("Meaning \(number)")
    }
}
