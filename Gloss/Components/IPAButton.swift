import SwiftUI

/// A play pill: accent play circle, optional UK/US label and the IPA.
/// Tapping it speaks the word with the matching offline voice.
struct IPAButton: View {
    enum Style {
        /// Grey pill on the word page.
        case card
        /// On the Word of the Day / iPad hero card.
        case hero
        /// Soft accent pill on the review card.
        case soft
    }

    var region: String?
    let ipa: String
    var style: Style = .card
    var compact = false
    var textStyle: GlossType = .callout
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var isNocturne: Bool { colorScheme == .dark }

    var body: some View {
        Button(action: action) {
            HStack(spacing: compact ? 8 : 6) {
                ZStack {
                    Circle().fill(circleFill)
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(circleIcon)
                        .offset(x: 1)
                }
                .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)
                .shadow(color: isNocturne ? Theme.glow : .clear, radius: 8)

                if let region {
                    Text(region)
                        .glossFont(.capsLabel, weight: .bold)
                        .tracking(0)
                        .foregroundStyle(regionColor)
                        .padding(.leading, 2)
                }
                Text(ipa)
                    .glossFont(textStyle)
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.leading, compact || style == .soft ? 4 : 6)
            .padding(.trailing, 14)
            .frame(minHeight: compact ? 36 : (style == .soft ? 40 : 44))
            .background(Capsule().fill(background))
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(region.map { "Play \($0) pronunciation" } ?? "Play pronunciation")
        .accessibilityValue(ipa)
    }

    private var background: Color {
        switch style {
        case .card: Theme.card
        case .soft: Theme.softAccent
        case .hero: isNocturne ? .white.opacity(0.06) : .white.opacity(0.16)
        }
    }

    private var border: Color {
        guard isNocturne else { return .clear }
        return style == .soft ? Theme.violetLine.opacity(0.5) : .white.opacity(0.10)
    }

    private var circleFill: Color {
        style == .hero && !isNocturne ? .white : Theme.accent
    }

    private var circleIcon: Color {
        style == .hero && !isNocturne ? .black : Theme.onAccent
    }

    private var textColor: Color {
        style == .hero && !isNocturne ? .white : Theme.label
    }

    private var regionColor: Color {
        style == .hero && !isNocturne ? .white.opacity(0.88) : Theme.secondaryLabel
    }
}
