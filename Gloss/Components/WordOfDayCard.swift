import SwiftUI

/// Hero card shared by the Word of the Day (Today) and the iPad word card.
/// Light mode: black card, white text, faint white rings in the top-right corner.
/// Dark mode (Nocturne): dark surface, violet inner border, violet rings and a glow.
struct HeroCardBackground: View {
    var cornerRadius: CGFloat = Theme.Radius.hero
    /// Ring set size; the iPad card uses bigger, fainter rings.
    var ringScale: CGFloat = 1
    /// Corner the rings are placed from, and their offset from it (before scaling).
    var ringAlignment: Alignment = .topTrailing
    var ringOffset = CGSize(width: 70, height: -70)
    /// The phrase cards show only the glow in dark mode, as in their design.
    var ringsInNocturne = true

    @Environment(\.colorScheme) private var colorScheme

    private struct Ring: Hashable {
        let radius: CGFloat
        let light: Double     // white ring opacity on the black card
        let nocturne: Double  // violet ring opacity in dark mode
    }

    private static let rings = [
        Ring(radius: 36, light: 0.16, nocturne: 0.32),
        Ring(radius: 66, light: 0.11, nocturne: 0.20),
        Ring(radius: 98, light: 0.07, nocturne: 0.12),
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isNocturne = colorScheme == .dark
        // Glow and rings are overlays so they never change the card's size.
        shape.fill(isNocturne ? Theme.card : Theme.accent)
            .overlay(alignment: ringAlignment) {
                ZStack {
                    if isNocturne {
                        // The glow is centred on the rings.
                        Circle()
                            .fill(RadialGradient(colors: [Theme.glow, Theme.glow.opacity(0)], center: .center,
                                                 startRadius: 0, endRadius: 160 * ringScale))
                            .frame(width: 320 * ringScale, height: 320 * ringScale)
                    }
                    ForEach(isNocturne && !ringsInNocturne ? [] : Self.rings, id: \.radius) { ring in
                        Circle()
                            .stroke(isNocturne ? Theme.violet.opacity(ring.nocturne) : Color.white.opacity(ring.light),
                                    lineWidth: isNocturne ? 1.6 : 2)
                            .frame(width: ring.radius * 2 * ringScale, height: ring.radius * 2 * ringScale)
                    }
                }
                .frame(width: 220 * ringScale, height: 220 * ringScale)
                .offset(x: ringOffset.width * ringScale, y: ringOffset.height * ringScale)
            }
            .clipShape(shape)
        .overlay {
            if isNocturne {
                shape.strokeBorder(Theme.violetLine, lineWidth: 1)
            }
        }
        .shadow(color: isNocturne ? .black.opacity(0.55) : .black.opacity(0.2), radius: isNocturne ? 25 : 16,
                y: isNocturne ? 20 : 14)
        .accessibilityHidden(true)
    }
}

struct WordOfDayCard: View {
    let entry: EntrySummary
    var example: String?
    var onPlay: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var isNocturne: Bool { colorScheme == .dark }
    /// Secondary text on the card.
    private var soft: Color { isNocturne ? Theme.secondaryLabel : .white.opacity(0.88) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Label and frequency chip side by side, stacked at accessibility sizes.
            let header = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
            header {
                Text("WORD OF THE DAY")
                    .glossFont(.capsLabel)
                    .foregroundStyle(soft)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(entry.band.title)
                    .glossFont(.capsLabel, weight: .semibold)
                    .tracking(0)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isNocturne ? Theme.chipLabel : .white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(isNocturne ? Color.white.opacity(0.06) : Color.white.opacity(0.16)))
                    .overlay(Capsule().strokeBorder(isNocturne ? Color.white.opacity(0.12) : .clear, lineWidth: 1))
            }
            Text(entry.word)
                .glossFont(.wordOfDay)
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .padding(.top, 26)
            if let dots = StressDots(entry: entry, style: isNocturne ? .standard : .inverted,
                                     textStyle: .callout, spacing: 14, showsHint: false) {
                dots.padding(.top, 10)
            }
            Text(entry.shortDef)
                .glossFont(.definitionLarge)
                .foregroundStyle(isNocturne ? Theme.label : .white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
            if let example {
                Text(example)
                    .glossFont(.callout)
                    .foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            HStack(spacing: 10) {
                if let ipa = entry.ipa {
                    IPAButton(ipa: ipa, style: .hero, compact: true, action: onPlay)
                } else {
                    IPAButton(ipa: "Listen", style: .hero, compact: true, action: onPlay)
                }
                Text(entry.pos)
                    .glossFont(.callout)
                    .foregroundStyle(soft)
            }
            .padding(.top, 20)
        }
        .padding(.top, 20)
        .padding(.horizontal, 22)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroCardBackground())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Word of the day: \(entry.word)")
    }
}
