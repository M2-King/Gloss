import SwiftUI

/// Type scale from the design, at the default text size. Every style scales with
/// Dynamic Type relative to a system text style, so the proportions stay the same.
enum GlossType {
    case largeTitle      // 34 bold
    case dateLine        // 13 semibold, caps
    case headword        // 52 bold, tight tracking
    case headwordPad     // 68 bold (iPad word page)
    case headwordHero    // 88 bold (iPad word card)
    case wordOfDay       // 46 bold
    case cardWord        // 44 bold (review card)
    case topHit          // 28 bold
    case phraseTitle     // 32 bold (phrase meaning card)
    case sectionHeader   // 22 bold
    case definition      // 18 semibold
    case definitionLarge // 20 semibold (Word of the Day)
    case heroDefinition  // 26 semibold (iPad word card)
    case heroExample     // 17 regular (iPad word card)
    case rowTitleLarge   // 19 semibold (iPad cards)
    case heroMeaning     // 19 semibold, tight (phrase meaning card)
    case example         // 16 regular
    case rowTitle        // 17 semibold
    case rowSubtitle     // 15 regular
    case body            // 17 regular
    case callout         // 15 regular
    case caption         // 13 regular
    case chip            // 13 semibold
    case capsLabel       // 12 bold, wide tracking
    case tag             // 11 bold, wide tracking

    var size: CGFloat {
        switch self {
        case .largeTitle: 34
        case .dateLine: 13
        case .headword: 52
        case .headwordPad: 68
        case .headwordHero: 88
        case .wordOfDay: 46
        case .cardWord: 44
        case .topHit: 28
        case .phraseTitle: 32
        case .sectionHeader: 22
        case .definition: 18
        case .definitionLarge: 20
        case .heroDefinition: 26
        case .heroExample: 17
        case .rowTitleLarge: 19
        case .heroMeaning: 19
        case .example: 16
        case .rowTitle: 17
        case .rowSubtitle: 15
        case .body: 17
        case .callout: 15
        case .caption: 13
        case .chip: 13
        case .capsLabel: 12
        case .tag: 11
        }
    }

    var weight: Font.Weight {
        switch self {
        case .largeTitle, .headword, .headwordPad, .headwordHero, .wordOfDay, .cardWord, .topHit,
             .phraseTitle, .sectionHeader, .capsLabel, .tag:
            .bold
        case .dateLine, .definition, .definitionLarge, .heroDefinition, .rowTitle, .rowTitleLarge, .heroMeaning,
             .chip:
            .semibold
        case .example, .heroExample, .rowSubtitle, .body, .callout, .caption:
            .regular
        }
    }

    /// Letter spacing as a fraction of the font size (CSS `em`).
    var trackingEm: CGFloat {
        switch self {
        case .headword, .headwordPad: -0.04
        case .headwordHero, .wordOfDay, .cardWord: -0.035
        case .topHit, .phraseTitle: -0.03
        case .largeTitle: -0.02
        case .sectionHeader, .definition, .definitionLarge, .heroMeaning: -0.01
        case .heroDefinition: -0.015
        case .dateLine: 0.02
        case .capsLabel: 0.08
        case .tag: 0.06
        default: 0
        }
    }

    var textStyle: Font.TextStyle {
        switch self {
        case .largeTitle, .headword, .headwordPad, .headwordHero, .wordOfDay, .cardWord: .largeTitle
        case .topHit, .phraseTitle: .title
        case .sectionHeader, .heroDefinition: .title2
        case .definitionLarge, .heroMeaning: .title3
        case .definition, .rowTitle, .rowTitleLarge, .heroExample, .body: .body
        case .example: .callout
        case .rowSubtitle, .callout: .subheadline
        case .dateLine, .caption, .chip: .footnote
        case .capsLabel: .caption
        case .tag: .caption2
        }
    }
}

private struct GlossFontModifier: ViewModifier {
    let style: GlossType
    let weight: Font.Weight?
    @ScaledMetric private var size: CGFloat

    init(style: GlossType, weight: Font.Weight?) {
        self.style = style
        self.weight = weight
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.textStyle)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: weight ?? style.weight))
            .tracking(size * style.trackingEm)
    }
}

extension View {
    /// Applies a design type style that scales with Dynamic Type.
    func glossFont(_ style: GlossType, weight: Font.Weight? = nil) -> some View {
        modifier(GlossFontModifier(style: style, weight: weight))
    }
}
