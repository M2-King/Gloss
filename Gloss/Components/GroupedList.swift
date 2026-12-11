import SwiftUI

/// A grey grouped card with hairline separators between rows (inset 16 on the left).
struct GroupedCard<Data: RandomAccessCollection, Row: View>: View where Data.Element: Identifiable {
    let items: Data
    @ViewBuilder let row: (Data.Element) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle().fill(Theme.separator).frame(height: 1)
                }
                row(item)
            }
        }
        .padding(.leading, 16)
        .cardBackground()
    }
}

/// A word with its one-line meaning and a chevron, as in Recent and Saved.
struct WordRow<Accessory: View>: View {
    let word: String
    let meaning: String
    var minHeight: CGFloat = 62
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(word)
                    .glossFont(.rowTitle)
                    .foregroundStyle(Theme.label)
                Text(meaning)
                    .glossFont(.rowSubtitle)
                    .foregroundStyle(Theme.secondaryLabel)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            accessory()
        }
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension WordRow where Accessory == Chevron {
    init(word: String, meaning: String, minHeight: CGFloat = 62) {
        self.init(word: word, meaning: meaning, minHeight: minHeight) { Chevron() }
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.chevron)
            .accessibilityHidden(true)
    }
}

/// Section header: 22 bold with an optional trailing link.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .glossFont(.sectionHeader)
                .foregroundStyle(Theme.label)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// Small grey caption above a list ("Top hit", "More words", "This week").
struct ListCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .glossFont(.callout, weight: .semibold)
            .foregroundStyle(Theme.secondaryLabel)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Large screen title with an optional line above (Today) or below (Saved).
struct ScreenTitle<Trailing: View>: View {
    let title: String
    var above: String?
    var below: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if let above {
                    Text(above)
                        .glossFont(.dateLine)
                        .foregroundStyle(Theme.secondaryLabel)
                }
                Text(title)
                    .glossFont(.largeTitle)
                    .foregroundStyle(Theme.label)
                    .accessibilityAddTraits(.isHeader)
                if let below {
                    Text(below)
                        .glossFont(.callout)
                        .foregroundStyle(Theme.secondaryLabel)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
    }
}

extension ScreenTitle where Trailing == EmptyView {
    init(_ title: String, above: String? = nil, below: String? = nil) {
        self.init(title: title, above: above, below: below) { EmptyView() }
    }
}
