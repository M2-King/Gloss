import SwiftUI

/// Text in which every word can be tapped to open its own page (key learner
/// feature). Harder (less frequent) words get a dotted accent underline, and the
/// headword and its forms are shown in bold.
struct TappableText: View {
    let text: String
    var style: GlossType = .definition
    var color: Color = Theme.label
    /// Lower-case spellings to show in bold (the headword and its forms).
    var emphasis: Set<String> = []
    var links: [String: TokenLink] = [:]
    var underlineColor: Color = Theme.accent
    var emphasisColor: Color = Theme.label
    var onOpen: (TokenLink) -> Void = { _ in }

    @ScaledMetric private var space: CGFloat
    @ScaledMetric private var lineGap: CGFloat

    init(_ text: String, style: GlossType = .definition, color: Color = Theme.label,
         emphasis: Set<String> = [], links: [String: TokenLink] = [:],
         underlineColor: Color = Theme.accent, emphasisColor: Color = Theme.label,
         onOpen: @escaping (TokenLink) -> Void = { _ in }) {
        self.text = text
        self.style = style
        self.color = color
        self.emphasis = emphasis
        self.links = links
        self.underlineColor = underlineColor
        self.emphasisColor = emphasisColor
        self.onOpen = onOpen
        _space = ScaledMetric(wrappedValue: style.size * 0.27, relativeTo: style.textStyle)
        _lineGap = ScaledMetric(wrappedValue: style.size * 0.3, relativeTo: style.textStyle)
    }

    var body: some View {
        let chunks = WordChunk.split(text)
        FlowLayout(spacing: space, lineSpacing: lineGap) {
            ForEach(chunks) { chunk in
                chunkView(chunk)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityActions {
            ForEach(hardWords(in: chunks), id: \.self) { word in
                if let link = links[word] {
                    Button("Look up \(link.word)") { onOpen(link) }
                }
            }
        }
    }

    @ViewBuilder
    private func chunkView(_ chunk: WordChunk) -> some View {
        let key = chunk.key
        let isEmphasis = emphasis.contains(key)
        let link = isEmphasis ? nil : links[key]
        let isHard = link.map { $0.band != .common } ?? false
        let label = HStack(spacing: 0) {
            if !chunk.lead.isEmpty { Text(chunk.lead) }
            Text(chunk.core)
                .fontWeight(isEmphasis ? .semibold : nil)
                .foregroundStyle(isEmphasis ? emphasisColor : (isHard ? emphasisColor : color))
                .underline(isHard, pattern: .dot, color: underlineColor)
            if !chunk.trail.isEmpty { Text(chunk.trail) }
        }
        .glossFont(style)
        .foregroundStyle(color)
        .fixedSize()

        if let link {
            Button { onOpen(link) } label: { label.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            label
        }
    }

    private func hardWords(in chunks: [WordChunk]) -> [String] {
        var seen = Set<String>()
        return chunks.compactMap { chunk in
            guard let link = links[chunk.key], link.band != .common, !emphasis.contains(chunk.key),
                  seen.insert(chunk.key).inserted else { return nil }
            return chunk.key
        }
    }
}

/// A word with the punctuation stuck to it: “(rain),” -> lead “(”, core “rain”, trail “),”.
nonisolated struct WordChunk: Identifiable, Hashable, Sendable {
    let id: Int
    let lead: String
    let core: String
    let trail: String

    /// Lower-case lookup key.
    var key: String { DictionaryStore.normalize(core) }

    static func split(_ text: String) -> [WordChunk] {
        text.split(whereSeparator: \.isWhitespace).enumerated().map { index, piece in
            let s = String(piece)
            let isWordChar: (Character) -> Bool = { $0.isLetter || $0.isNumber }
            guard let first = s.firstIndex(where: isWordChar),
                  let last = s.lastIndex(where: isWordChar) else {
                return WordChunk(id: index, lead: s, core: "", trail: "")
            }
            return WordChunk(id: index,
                             lead: String(s[s.startIndex..<first]),
                             core: String(s[first...last]),
                             trail: String(s[s.index(after: last)...]))
        }
    }

    /// Every lookup key in a set of texts (for one batched dictionary query).
    static func keys(in texts: [String]) -> Set<String> {
        Set(texts.flatMap { split($0).map(\.key) }.filter { !$0.isEmpty })
    }
}
