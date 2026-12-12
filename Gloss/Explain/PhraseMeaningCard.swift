import SwiftUI
import UIKit

/// What the card at the top of a phrase search shows.
enum MeaningCardState: Equatable {
    /// The phrase is a dictionary entry ("break the ice"): its definition, no model call.
    case dictionary(EntrySummary)
    /// Apple Intelligence is writing the meaning: a shimmer line.
    case loading
    /// Apple Intelligence's meaning.
    case written(String)
    /// No dictionary entry and no model (or it failed): one grey line instead of the card.
    case unavailable

    var isModel: Bool {
        switch self {
        case .loading, .written: true
        case .dictionary, .unavailable: false
        }
    }
}

/// The device's name for "On this iPhone" and the footnotes.
enum ThisDevice {
    static var name: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

/// Search, 2–6 words: the hero card with the whole phrase's meaning.
/// Light mode: black card with white rings. Nocturne: #12131A, violet line and glow.
struct PhraseMeaningCard: View {
    let phrase: String
    let state: MeaningCardState
    let isSaved: Bool
    /// Hidden when Apple Intelligence is not available.
    let canAddSentence: Bool
    let onAddSentence: () -> Void
    let onSave: () -> Void
    /// Dictionary card: "Full entry ›" opens the phrase's word page.
    var onOpenEntry: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var isNocturne: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Text(phrase)
                .glossFont(.phraseTitle)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 18)
                .accessibilityAddTraits(.isHeader)
            meaning
                .padding(.top, 10)
            buttons
                .padding(.top, 18)
            if state.isModel {
                Text("Written by Apple Intelligence on this \(ThisDevice.name). It can be wrong.")
                    .glossFont(.caption)
                    .foregroundStyle(isNocturne ? Theme.secondaryLabel : .white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
            } else if case .dictionary = state, let onOpenEntry {
                Button(action: onOpenEntry) {
                    Text("Full entry ›")
                        .glossFont(.callout, weight: .semibold)
                        .foregroundStyle(isNocturne ? Theme.accent : .white.opacity(0.88))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .padding(.bottom, -12)
                .accessibilityLabel("Full entry")
                .accessibilityHint("Opens this phrase's page")
            }
        }
        .padding(.top, 20)
        .padding(.horizontal, 22)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroCardBackground(ringOffset: CGSize(width: 80, height: -80), ringsInNocturne: false))
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        // Label and chip side by side, stacked at accessibility sizes.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            Text(state.isModel ? "PHRASE" : "DICTIONARY")
                .glossFont(.capsLabel)
                .foregroundStyle(isNocturne ? Theme.accent : .white.opacity(0.88))
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if state.isModel {
                Text("On this \(ThisDevice.name)")
                    .glossFont(.capsLabel, weight: .semibold)
                    .tracking(0)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isNocturne ? Theme.label : .white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(isNocturne ? Theme.softAccent : Color.white.opacity(0.16)))
            }
        }
    }

    @ViewBuilder
    private var meaning: some View {
        switch state {
        case .dictionary(let entry):
            meaningText(entry.shortDef)
        case .written(let text):
            meaningText(text)
        case .loading, .unavailable:
            ShimmerLines(color: isNocturne ? .white.opacity(0.10) : .white.opacity(0.22))
        }
    }

    private func meaningText(_ text: String) -> some View {
        Text(text)
            .glossFont(.heroMeaning)
            .foregroundStyle(isNocturne ? Theme.label : .white)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if canAddSentence {
                Button(action: onAddSentence) {
                    CardButtonLabel(title: "Add the sentence", symbol: "text.bubble")
                        .foregroundStyle(isNocturne ? Theme.onAccent : Theme.accent)
                        .background(Capsule().fill(isNocturne ? Theme.accent : Color.white))
                        .shadow(color: isNocturne ? Theme.glow : .clear, radius: 9)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Explains the phrase in the sentence where you saw it")
            }
            Button(action: onSave) {
                CardButtonLabel(title: isSaved ? "Saved" : "Save", symbol: isSaved ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(isNocturne ? Theme.label : .white)
                    .background(Capsule().fill(isNocturne ? Color.white.opacity(0.06) : Color.white.opacity(0.16)))
                    .overlay(Capsule().strokeBorder(isNocturne ? Color.white.opacity(0.12) : .clear, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(state == .loading)
            .opacity(state == .loading ? 0.5 : 1)
            .sensoryFeedback(.success, trigger: isSaved) { _, new in new }
            .accessibilityLabel(isSaved ? "Saved to Word Book" : "Save to Word Book")
        }
    }
}

/// A 44 pt capsule button label on the hero cards: icon and title.
struct CardButtonLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .accessibilityHidden(true)
            Text(title)
                .glossFont(.callout, weight: .semibold)
                .lineLimit(1)
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .frame(minHeight: 44)
        .contentShape(Capsule())
    }
}

/// Two soft lines that pulse where text is still being written (steady with Reduce Motion).
struct ShimmerLines: View {
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule().fill(color).frame(height: 12)
            Capsule().fill(color).frame(height: 12).padding(.trailing, 90)
        }
        .padding(.vertical, 7)
        .opacity(reduceMotion ? 0.8 : (bright ? 1 : 0.45))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: bright)
        .onAppear { bright = true }
        .accessibilityElement()
        .accessibilityLabel("Writing the meaning")
    }
}
