import SwiftUI

/// Floating "Save to Word Book" button (Liquid Glass). Toggles to
/// "Saved · review tomorrow".
struct GlassSaveButton: View {
    let isSaved: Bool
    var savedTitle = "Saved · review tomorrow"
    /// Full-width bar (iPhone) or a pill (iPad word card).
    var isPill = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var isNocturne: Bool { colorScheme == .dark }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isSaved ? "checkmark" : "bookmark")
                    .font(.system(size: isPill ? 15 : 17, weight: .semibold))
                Text(isSaved ? savedTitle : "Save to Word Book")
                    .glossFont(isPill ? .callout : .body, weight: .semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSaved ? Theme.label : Theme.onAccent)
            .padding(.horizontal, isPill ? 16 : 20)
            .frame(maxWidth: isPill ? nil : .infinity, minHeight: isPill ? 44 : 56)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // A floating control: grow with Dynamic Type, but not so far that it covers the page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .glassEffect(isSaved ? .regular.interactive() : .regular.tint(Theme.accent).interactive(), in: .capsule)
        .shadow(color: !isSaved && isNocturne ? Theme.violet.opacity(0.35) : .clear, radius: 15)
        .sensoryFeedback(.success, trigger: isSaved) { _, new in new }
        .accessibilityLabel(isSaved ? "Saved to Word Book. Review tomorrow." : "Save to Word Book")
        .accessibilityHint(isSaved ? "Removes the word from your Word Book" : "Adds the word to your Word Book")
    }
}
