import SwiftUI
import UIKit

/// Colour tokens. Light mode is "White & black", dark mode is "Nocturne".
/// Both modes share layouts, type and spacing; only colours and the glow change.
enum Theme {
    static let background = Color(light: 0xFFFFFF, dark: 0x07080B)
    /// Cards and grouped surfaces.
    static let card = Color(light: 0xF5F5F7, dark: 0x12131A)
    /// 1 pt inner border on cards (dark mode only).
    static let cardBorder = Color(light: .clear, dark: UIColor(white: 1, alpha: 0.07))
    static let separator = Color(light: UIColor(hex: 0xE3E3E8), dark: UIColor(white: 1, alpha: 0.08))
    static let label = Color(light: 0x1D1D1F, dark: 0xF2F3F7)
    static let secondaryLabel = Color(light: 0x6C6C70, dark: 0x8B8E9C)
    /// Text on chips and tags.
    static let chipLabel = Color(light: 0x3C3C43, dark: 0xC9CBD6)
    static let accent = Color(light: 0x000000, dark: 0x8B7CFF)
    /// Text and icons on an accent fill.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x07080B)
    /// Badges, selected tab, number circles.
    static let softAccent = Color(light: UIColor(red: 224 / 255, green: 224 / 255, blue: 224 / 255, alpha: 1),
                                  dark: UIColor(hex: 0x8B7CFF, alpha: 0.14))
    static let chip = Color(light: UIColor(red: 118 / 255, green: 118 / 255, blue: 128 / 255, alpha: 0.12),
                            dark: UIColor(white: 1, alpha: 0.06))
    /// Outline of opposite chips and secondary buttons.
    static let outline = Color(light: UIColor(hex: 0xD1D1D6), dark: UIColor(white: 1, alpha: 0.18))
    /// Small, unstressed stress dots.
    static let quietDot = Color(light: 0xC7C7CC, dark: 0x3A3C48)
    static let chevron = Color(light: 0xC4C4C7, dark: 0x4A4C58)
    /// Familiarity ring track.
    static let ringTrack = Color(light: UIColor(hex: 0xD8D8DC), dark: UIColor(white: 1, alpha: 0.10))

    /// Nocturne violet, used for glows in dark mode.
    static let violet = Color(UIColor(hex: 0x8B7CFF))
    static let glow = Color(UIColor(hex: 0x8B7CFF, alpha: 0.28))
    static let violetLine = Color(UIColor(hex: 0x8B7CFF, alpha: 0.4))

    enum Radius {
        static let card: CGFloat = 22
        static let hero: CGFloat = 28
        static let review: CGFloat = 32
    }

    /// Side margin on iPhone.
    static let margin: CGFloat = 20
    /// Side margin on iPad.
    static let padMargin: CGFloat = 40
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    /// A colour that follows the current light/dark appearance.
    init(light: UIColor, dark: UIColor) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    init(light: UInt32, dark: UInt32) {
        self.init(light: UIColor(hex: light), dark: UIColor(hex: dark))
    }
}

extension View {
    /// Grouped-surface background: #F5F5F7 in light mode, #12131A with a faint
    /// inner border in dark mode.
    func cardBackground(radius: CGFloat = Theme.Radius.card) -> some View {
        background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.card)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Theme.cardBorder, lineWidth: 1)
                )
        )
    }
}
